-- Codes partenaires : un lycée, une mairie ou une association offre WakeApp à ses
-- membres pour une période donnée (Timo, 19/11/2026 : God jusqu'au 31 août).
--
-- Un code a un nombre de places : un code commun pour tout un lycée en a autant
-- que d'élèves, un code individuel en a une. L'activation se fait sur le site
-- (the-wakeapp.com/acces/?c=<code>), jamais dans l'app : Apple interdit de
-- débloquer des fonctions payantes par un mécanisme maison dans l'app (3.1.1).
--
-- L'accès passe par premium_override + premium_override_expires_at, que lisent
-- déjà l'app en ligne (premium) et la refonte (_wakeapp_access : god). Aucune
-- mise à jour de l'app n'est nécessaire.

create table if not exists public.partner_codes (
  id uuid primary key default gen_random_uuid(),
  code text not null unique
    check (code = lower(code) and code ~ '^[a-z0-9][a-z0-9-]{5,63}$'),
  partner_name text not null,
  partner_kind text not null default 'lycee'
    check (partner_kind in ('lycee', 'mairie', 'association', 'autre')),
  access_ends_at timestamptz not null,
  max_redemptions integer not null check (max_redemptions > 0),
  active boolean not null default true,
  note text,
  created_at timestamptz not null default now()
);

create table if not exists public.partner_redemptions (
  id uuid primary key default gen_random_uuid(),
  code_id uuid not null references public.partner_codes (id) on delete cascade,
  user_id uuid not null references auth.users (id) on delete cascade,
  redeemed_at timestamptz not null default now(),
  constraint partner_redemptions_code_user_key unique (code_id, user_id)
);

create index if not exists partner_redemptions_user_idx
  on public.partner_redemptions (user_id);

-- Aucun accès direct depuis l'app ou le site : tout passe par les deux fonctions.
alter table public.partner_codes enable row level security;
alter table public.partner_redemptions enable row level security;
revoke all on public.partner_codes from anon, authenticated;
revoke all on public.partner_redemptions from anon, authenticated;

-- Ce que la page montre avant toute connexion : le nom du partenaire, la date de
-- fin, et si le code peut encore servir. Le nombre de places n'est pas révélé.
create or replace function public.partner_code_info(p_code text)
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select case
    when c.id is null then jsonb_build_object('status', 'unknown')
    else jsonb_build_object(
      'status',
        case
          when not c.active then 'inactive'
          when c.access_ends_at <= now() then 'expired'
          when (select count(*) from public.partner_redemptions r where r.code_id = c.id)
               >= c.max_redemptions then 'full'
          else 'ok'
        end,
      'partner_name', c.partner_name,
      'partner_kind', c.partner_kind,
      'access_ends_at', c.access_ends_at
    )
  end
  from (select 1) as one
  left join public.partner_codes c on c.code = lower(trim(p_code));
$$;

-- Active le code pour le compte connecté. Rejouable : un compte qui a déjà
-- activé ce code reçoit `already`, sans consommer de place.
--
-- Un accès offert plus long qui existe déjà (sans fin, ou finissant plus tard)
-- est gardé tel quel : activer un code ne raccourcit jamais un accès.
create or replace function public.redeem_partner_code(p_code text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_code public.partner_codes%rowtype;
  v_used integer;
begin
  if v_uid is null then
    return jsonb_build_object('status', 'not_signed_in');
  end if;

  -- Verrou sur la ligne du code : deux activations simultanées ne peuvent pas
  -- prendre la dernière place toutes les deux.
  select * into v_code
  from public.partner_codes
  where code = lower(trim(p_code))
  for update;

  if not found then
    return jsonb_build_object('status', 'unknown');
  end if;

  if exists (
    select 1 from public.partner_redemptions
    where code_id = v_code.id and user_id = v_uid
  ) then
    return jsonb_build_object(
      'status', 'already',
      'partner_name', v_code.partner_name,
      'access_ends_at', v_code.access_ends_at);
  end if;

  if not v_code.active then
    return jsonb_build_object('status', 'inactive');
  end if;
  if v_code.access_ends_at <= now() then
    return jsonb_build_object('status', 'expired');
  end if;

  select count(*) into v_used
  from public.partner_redemptions
  where code_id = v_code.id;
  if v_used >= v_code.max_redemptions then
    return jsonb_build_object('status', 'full');
  end if;

  insert into public.partner_redemptions (code_id, user_id)
  values (v_code.id, v_uid);

  insert into public.user_entitlements (
    created_by,
    premium_override,
    premium_override_reason,
    premium_override_expires_at
  )
  values (v_uid, true, 'partner:' || v_code.code, v_code.access_ends_at)
  on conflict (created_by) do update set
    premium_override_reason = case
      when user_entitlements.premium_override
        and (user_entitlements.premium_override_expires_at is null
             or user_entitlements.premium_override_expires_at > excluded.premium_override_expires_at)
      then user_entitlements.premium_override_reason
      else excluded.premium_override_reason
    end,
    premium_override_expires_at = case
      when user_entitlements.premium_override
        and (user_entitlements.premium_override_expires_at is null
             or user_entitlements.premium_override_expires_at > excluded.premium_override_expires_at)
      then user_entitlements.premium_override_expires_at
      else excluded.premium_override_expires_at
    end,
    premium_override = true;

  return jsonb_build_object(
    'status', 'ok',
    'partner_name', v_code.partner_name,
    'access_ends_at', v_code.access_ends_at);
end;
$$;

-- Supabase accorde l'exécution des nouvelles fonctions à anon et authenticated
-- par défaut, en plus de PUBLIC : on retire tout, puis on donne le strict besoin.
revoke all on function public.partner_code_info(text) from public, anon, authenticated;
revoke all on function public.redeem_partner_code(text) from public, anon, authenticated;
grant execute on function public.partner_code_info(text) to anon, authenticated;
grant execute on function public.redeem_partner_code(text) to authenticated;
