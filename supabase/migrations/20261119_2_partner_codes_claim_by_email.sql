-- Codes partenaires, ordre inversé (Timo, 19/11/2026) : l'élève donne d'abord son
-- email sur la page du lycée, puis crée son compte dans l'app, et l'accès est
-- déjà là.
--
-- Le site ne vérifie plus rien par email : l'accès ne s'applique qu'à un compte
-- dont l'email est confirmé, et c'est l'inscription dans l'app qui le confirme.
-- Taper l'email de quelqu'un d'autre ne fait que lui offrir l'accès.
--
-- Une place n'est prise qu'au moment où l'accès arrive sur un compte : un email
-- noté sans compte derrière ne consomme rien. Le nombre d'emails en attente par
-- code est plafonné, pour qu'on ne puisse pas remplir la table.
--
-- Remplace redeem_partner_code (activation par un compte connecté sur le site).

drop function if exists public.redeem_partner_code(text);

create table if not exists public.partner_pending_grants (
  id uuid primary key default gen_random_uuid(),
  code_id uuid not null references public.partner_codes (id) on delete cascade,
  email text not null check (email = lower(email)),
  created_at timestamptz not null default now(),
  applied_at timestamptz,
  user_id uuid references auth.users (id) on delete set null,
  constraint partner_pending_grants_code_email_key unique (code_id, email)
);

create index if not exists partner_pending_grants_email_idx
  on public.partner_pending_grants (email)
  where applied_at is null;

alter table public.partner_pending_grants enable row level security;
revoke all on public.partner_pending_grants from anon, authenticated;

-- Donne l'accès d'un code à un compte. Seul endroit qui prend une place et écrit
-- l'accès : la page (compte déjà existant) et l'inscription y passent toutes deux.
-- Statuts : ok, already, inactive, expired, full.
create or replace function public._apply_partner_grant(p_user uuid, p_code_id uuid)
returns text
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_code public.partner_codes%rowtype;
  v_used integer;
begin
  -- Verrou sur la ligne du code : deux comptes ne peuvent pas prendre la
  -- dernière place en même temps.
  select * into v_code from public.partner_codes where id = p_code_id for update;
  if not found then return 'inactive'; end if;

  if exists (
    select 1 from public.partner_redemptions
    where code_id = v_code.id and user_id = p_user
  ) then
    return 'already';
  end if;
  if not v_code.active then return 'inactive'; end if;
  if v_code.access_ends_at <= now() then return 'expired'; end if;

  select count(*) into v_used from public.partner_redemptions where code_id = v_code.id;
  if v_used >= v_code.max_redemptions then return 'full'; end if;

  insert into public.partner_redemptions (code_id, user_id) values (v_code.id, p_user);

  -- Un accès offert plus long qui existe déjà (sans fin, ou finissant plus tard)
  -- est gardé : un code ne raccourcit jamais un accès.
  insert into public.user_entitlements (
    created_by, premium_override, premium_override_reason, premium_override_expires_at
  )
  values (p_user, true, 'partner:' || v_code.code, v_code.access_ends_at)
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

  return 'ok';
end;
$$;

-- Ce que la page appelle quand l'élève donne son email. Note l'email pour ce
-- code et, si un compte confirmé existe déjà avec cette adresse, lui donne
-- l'accès tout de suite.
--
-- La réponse est la même qu'il existe un compte ou non : la page ne doit pas
-- permettre de savoir qui a un compte WakeApp.
create or replace function public.claim_partner_code(p_code text, p_email text)
returns jsonb
language plpgsql
volatile
security definer
set search_path = public
as $$
declare
  v_email text := lower(trim(p_email));
  v_code public.partner_codes%rowtype;
  v_used integer;
  v_pending integer;
  v_user uuid;
  v_status text;
begin
  select * into v_code from public.partner_codes where code = lower(trim(p_code));
  if not found then return jsonb_build_object('status', 'unknown'); end if;
  if not v_code.active then return jsonb_build_object('status', 'inactive'); end if;
  if v_code.access_ends_at <= now() then return jsonb_build_object('status', 'expired'); end if;

  select count(*) into v_used from public.partner_redemptions where code_id = v_code.id;
  if v_used >= v_code.max_redemptions then return jsonb_build_object('status', 'full'); end if;

  if v_email is null or v_email !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' or length(v_email) > 254 then
    return jsonb_build_object('status', 'invalid_email');
  end if;

  -- Plafond des emails en attente : trois fois les places, et au moins 200 de
  -- marge pour un petit code.
  select count(*) into v_pending
  from public.partner_pending_grants
  where code_id = v_code.id and applied_at is null;
  if v_pending >= greatest(v_code.max_redemptions * 3, v_code.max_redemptions + 200) then
    return jsonb_build_object('status', 'full');
  end if;

  insert into public.partner_pending_grants (code_id, email)
  values (v_code.id, v_email)
  on conflict (code_id, email) do nothing;

  select u.id into v_user
  from auth.users u
  where lower(u.email) = v_email and u.email_confirmed_at is not null
  limit 1;

  if v_user is not null then
    v_status := public._apply_partner_grant(v_user, v_code.id);
    if v_status in ('ok', 'already') then
      update public.partner_pending_grants
      set applied_at = coalesce(applied_at, now()), user_id = v_user
      where code_id = v_code.id and email = v_email;
    end if;
  end if;

  return jsonb_build_object(
    'status', 'ok',
    'partner_name', v_code.partner_name,
    'access_ends_at', v_code.access_ends_at);
end;
$$;

-- À la confirmation d'un compte (inscription par code, Apple, Google) ou à un
-- changement d'email : les accès en attente pour cette adresse arrivent.
--
-- Ne doit jamais faire échouer une inscription : toute erreur est consignée et
-- l'inscription continue.
create or replace function public._apply_pending_partner_grants()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
declare
  v_pending record;
  v_status text;
begin
  if new.email is null or new.email_confirmed_at is null then
    return new;
  end if;

  begin
    for v_pending in
      select id, code_id
      from public.partner_pending_grants
      where email = lower(new.email) and applied_at is null
    loop
      v_status := public._apply_partner_grant(new.id, v_pending.code_id);
      if v_status in ('ok', 'already') then
        update public.partner_pending_grants
        set applied_at = now(), user_id = new.id
        where id = v_pending.id;
      end if;
    end loop;
  exception when others then
    raise warning 'partner grant for % failed: %', new.id, sqlerrm;
  end;

  return new;
end;
$$;

drop trigger if exists partner_grants_on_email_confirmed on auth.users;
create trigger partner_grants_on_email_confirmed
  after insert or update of email_confirmed_at, email on auth.users
  for each row
  when (new.email_confirmed_at is not null)
  execute function public._apply_pending_partner_grants();

-- Supabase accorde l'exécution des nouvelles fonctions à anon et authenticated :
-- on retire tout, puis on donne le strict besoin.
revoke all on function public._apply_partner_grant(uuid, uuid) from public, anon, authenticated;
revoke all on function public._apply_pending_partner_grants() from public, anon, authenticated;
revoke all on function public.claim_partner_code(text, text) from public, anon, authenticated;
grant execute on function public.claim_partner_code(text, text) to anon, authenticated;
