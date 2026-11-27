-- 20261010_1_billing_baseline.sql
--
-- BASELINE BILLING — état réel de la prod relevé le 10/10/2026 (lot L01 de la
-- refonte 3 plans).
--
-- POURQUOI
-- --------
-- Les tables et fonctions billing n'ont jamais eu de migration : elles vivent
-- dans des .sql à la racine du dépôt (supabase_p1_premium_constraints.sql,
-- supabase_premium_foundation_v2.sql, supabase_premium_launch_controls_v3.sql,
-- supabase_billing_revenuecat_v4.sql) appliqués à la main. Ce fichier recrée
-- cet état de façon IDEMPOTENTE pour qu'un rejeu des migrations reconstruise
-- la base.
--
-- SUR LA PROD, CE FICHIER NE CHANGE RIEN : chaque objet existe déjà à l'identique
-- (create table if not exists, contraintes/index conditionnels, create or
-- replace function avec le corps exact relevé, policies recréées à l'identique).
-- Il n'ajoute AUCUNE colonne : le plan (tier, tier_override) arrive dans
-- 20261010_2_access_tiers.sql, qui s'applique APRÈS ce fichier.
--
-- ⚠️ ORDRE : 20261010_2_access_tiers.sql trie AVANT celui-ci par ordre
-- alphabétique. Les appliquer à la main dans l'ordre baseline → access_tiers
-- (access_tiers refuse de s'exécuter si la baseline manque).

begin;

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. app_configs (table de configuration lue par l'app avant connexion)
-- ─────────────────────────────────────────────────────────────────────────────

create table if not exists public.app_configs (
  id uuid default gen_random_uuid() not null,
  created_at timestamptz default now(),
  config_key text,
  config_value jsonb,
  constraint app_configs_pkey primary key (id)
);

create unique index if not exists app_configs_config_key_uidx
  on public.app_configs (config_key);

alter table public.app_configs enable row level security;

-- Deux policies de lecture coexistent en prod (l'une posée au dashboard, l'autre
-- par 20260525_app_configs_rls.sql). Aucune policy d'écriture : service_role seul.
drop policy if exists "Everyone can read app configs" on public.app_configs;
create policy "Everyone can read app configs"
  on public.app_configs
  for select
  to public
  using (true);

drop policy if exists "app_configs_select_public" on public.app_configs;
create policy "app_configs_select_public"
  on public.app_configs
  for select
  to anon, authenticated
  using (true);

-- Lignes de config : jamais écrasées si elles existent déjà (do nothing).
insert into public.app_configs (config_key, config_value)
values ('global', '{"free_launch_mode": true}'::jsonb)
on conflict (config_key) do nothing;

insert into public.app_configs (config_key, config_value)
values (
  'premium',
  jsonb_build_object(
    'billing_provider', 'revenuecat',
    'revenuecat_entitlement_id', 'premium',
    'revenuecat_offering_id', 'default',
    'revenuecat_ios_api_key', '',
    'revenuecat_android_api_key', '',
    'paywall_enabled', true,
    'launch_mode_enabled', false,
    'launch_premium_labels_enabled', true,
    'grandfathering_enabled', true,
    'early_discount_enabled', true,
    'early_discount_kind', 'percentage',
    'early_discount_percent', 20,
    'early_discount_price_id', null,
    'tasks_free_limit', 5,
    'habits_free_limit', 3,
    'notes_free_limit', 50,
    'focus_free_daily_limit', 1,
    'focus_free_max_duration_minutes', 30,
    'ceo_free_weekly_limit', 1,
    'ceo_free_max_duration_minutes', 60,
    'free_themes', jsonb_build_array('carbon_system', 'ember_protocol', 'cloud_studio'),
    'premium_themes', jsonb_build_array('modern_desert', 'royal_violet'),
    'server_free_limits_enforced', true
  )
)
on conflict (config_key) do nothing;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. billing_subscriptions (miroir de l'abonnement RevenueCat, 1 ligne / user)
-- ─────────────────────────────────────────────────────────────────────────────

create table if not exists public.billing_subscriptions (
  id uuid default gen_random_uuid() not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid not null,
  status text default 'none' not null,
  provider text default 'manual' not null,
  external_customer_id text,
  external_subscription_id text,
  trial_ends_at timestamptz,
  period_ends_at timestamptz,
  product_id text,
  price_id text,
  period_starts_at timestamptz,
  canceled_at timestamptz,
  is_founding_plan boolean default false not null,
  provider_payload jsonb,
  last_synced_at timestamptz,
  constraint billing_subscriptions_pkey primary key (id)
);

do $$
begin
  if not exists (select 1 from pg_constraint
                 where conname = 'billing_subscriptions_status_check'
                   and conrelid = 'public.billing_subscriptions'::regclass) then
    alter table public.billing_subscriptions
      add constraint billing_subscriptions_status_check
      check (status in ('none', 'inactive', 'active', 'trialing', 'past_due', 'canceled'));
  end if;

  -- Cascade à la suppression du compte (20260527_unblock_user_deletion_billing_fks.sql).
  if not exists (select 1 from pg_constraint
                 where conname = 'billing_subscriptions_created_by_fkey'
                   and conrelid = 'public.billing_subscriptions'::regclass) then
    alter table public.billing_subscriptions
      add constraint billing_subscriptions_created_by_fkey
      foreign key (created_by) references auth.users(id) on delete cascade;
  end if;
end $$;

create unique index if not exists billing_subscriptions_created_by_uidx
  on public.billing_subscriptions (created_by);
create index if not exists billing_subscriptions_status_idx
  on public.billing_subscriptions (status);
create index if not exists billing_subscriptions_period_ends_idx
  on public.billing_subscriptions (period_ends_at desc);

alter table public.billing_subscriptions enable row level security;

drop policy if exists "billing_subscriptions_own" on public.billing_subscriptions;
drop policy if exists "billing_subscriptions_select_own" on public.billing_subscriptions;
create policy "billing_subscriptions_select_own"
  on public.billing_subscriptions
  for select
  to authenticated
  using (auth.uid() = created_by);

CREATE OR REPLACE FUNCTION public.set_billing_subscriptions_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

drop trigger if exists trg_billing_subscriptions_updated_at on public.billing_subscriptions;
create trigger trg_billing_subscriptions_updated_at
  before update on public.billing_subscriptions
  for each row execute function public.set_billing_subscriptions_updated_at();

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. user_entitlements (overrides, grandfathering, remises de lancement)
-- ─────────────────────────────────────────────────────────────────────────────

create table if not exists public.user_entitlements (
  id uuid default gen_random_uuid() not null,
  created_at timestamptz default now() not null,
  updated_at timestamptz default now() not null,
  created_by uuid not null,
  early_launch_user boolean default false not null,
  early_launch_qualified_at timestamptz,
  is_grandfathered boolean default false not null,
  grandfather_reason text,
  theme_bundle_granted boolean default false not null,
  theme_bundle_source text,
  discount_eligible boolean default false not null,
  discount_kind text,
  discount_percent integer,
  discount_price_id text,
  badge_code text,
  premium_override boolean default false not null,
  premium_override_reason text,
  premium_override_expires_at timestamptz,
  constraint user_entitlements_pkey primary key (id),
  constraint user_entitlements_created_by_key unique (created_by)
);

do $$
begin
  if not exists (select 1 from pg_constraint
                 where conname = 'user_entitlements_discount_percent_check'
                   and conrelid = 'public.user_entitlements'::regclass) then
    alter table public.user_entitlements
      add constraint user_entitlements_discount_percent_check
      check (discount_percent is null or (discount_percent >= 0 and discount_percent <= 100));
  end if;

  if not exists (select 1 from pg_constraint
                 where conname = 'user_entitlements_discount_kind_check'
                   and conrelid = 'public.user_entitlements'::regclass) then
    alter table public.user_entitlements
      add constraint user_entitlements_discount_kind_check
      check (discount_kind is null or discount_kind in ('percentage', 'price_id', 'founding_price'));
  end if;

  if not exists (select 1 from pg_constraint
                 where conname = 'user_entitlements_badge_code_check'
                   and conrelid = 'public.user_entitlements'::regclass) then
    alter table public.user_entitlements
      add constraint user_entitlements_badge_code_check
      check (badge_code is null or badge_code in ('early_user', 'founding_member'));
  end if;

  if not exists (select 1 from pg_constraint
                 where conname = 'user_entitlements_created_by_fkey'
                   and conrelid = 'public.user_entitlements'::regclass) then
    alter table public.user_entitlements
      add constraint user_entitlements_created_by_fkey
      foreign key (created_by) references auth.users(id) on delete cascade;
  end if;
end $$;

create index if not exists user_entitlements_created_by_idx
  on public.user_entitlements (created_by);

alter table public.user_entitlements enable row level security;

drop policy if exists "user_entitlements_own" on public.user_entitlements;
drop policy if exists "user_entitlements_select_own" on public.user_entitlements;
create policy "user_entitlements_select_own"
  on public.user_entitlements
  for select
  to authenticated
  using (auth.uid() = created_by);

CREATE OR REPLACE FUNCTION public.set_user_entitlements_updated_at()
 RETURNS trigger
 LANGUAGE plpgsql
AS $function$
begin
  new.updated_at = now();
  return new;
end;
$function$;

drop trigger if exists trg_user_entitlements_updated_at on public.user_entitlements;
create trigger trg_user_entitlements_updated_at
  before update on public.user_entitlements
  for each row execute function public.set_user_entitlements_updated_at();

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. billing_webhook_events (journal des livraisons RevenueCat)
-- ─────────────────────────────────────────────────────────────────────────────

create table if not exists public.billing_webhook_events (
  id uuid default gen_random_uuid() not null,
  created_at timestamptz default now() not null,
  provider text not null,
  event_id text not null,
  event_type text,
  created_by uuid,
  payload jsonb not null,
  constraint billing_webhook_events_pkey primary key (id)
);

do $$
begin
  -- On garde l'historique des événements après suppression du compte (set null).
  if not exists (select 1 from pg_constraint
                 where conname = 'billing_webhook_events_created_by_fkey'
                   and conrelid = 'public.billing_webhook_events'::regclass) then
    alter table public.billing_webhook_events
      add constraint billing_webhook_events_created_by_fkey
      foreign key (created_by) references auth.users(id) on delete set null;
  end if;
end $$;

create unique index if not exists billing_webhook_events_provider_event_uidx
  on public.billing_webhook_events (provider, event_id);

alter table public.billing_webhook_events enable row level security;

drop policy if exists "billing_webhook_events_none" on public.billing_webhook_events;
create policy "billing_webhook_events_none"
  on public.billing_webhook_events
  for select
  to authenticated
  using (false);

-- ─────────────────────────────────────────────────────────────────────────────
-- 5. Fonctions de limites gratuites (corps EXACTS de la prod, relevés par
--    pg_get_functiondef). _wakeapp_check_habits_free_limit n'existait dans
--    aucun fichier du dépôt : elle a été posée à la main en prod.
--    Elles disparaissent au lot L15 (nettoyage de la base), pas avant.
-- ─────────────────────────────────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public._wakeapp_is_premium(p_uid uuid)
 RETURNS boolean
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v boolean := false;
begin
  if p_uid is null then return false; end if;

  -- Active or trialing billing subscription.
  perform 1
  from public.billing_subscriptions
  where created_by = p_uid
    and status in ('active', 'trialing');
  if found then return true; end if;

  -- Entitlement-level overrides / grandfathering.
  select
    coalesce(premium_override, false)
      and (premium_override_expires_at is null
           or premium_override_expires_at > now())
    or coalesce(is_grandfathered, false)
  into v
  from public.user_entitlements
  where created_by = p_uid
  limit 1;

  return coalesce(v, false);
end;
$function$;

CREATE OR REPLACE FUNCTION public._wakeapp_enforcement_enabled()
 RETURNS boolean
 LANGUAGE sql
 STABLE
AS $function$
  select coalesce(
    (config_value ->> 'server_free_limits_enforced')::boolean,
    false
  )
  from public.app_configs
  where config_key = 'premium'
  limit 1;
$function$;

CREATE OR REPLACE FUNCTION public._wakeapp_free_limit(p_key text, p_default integer)
 RETURNS integer
 LANGUAGE sql
 STABLE
AS $function$
  select coalesce(
    nullif(config_value ->> p_key, '')::integer,
    p_default
  )
  from public.app_configs
  where config_key = 'premium'
  limit 1;
$function$;

CREATE OR REPLACE FUNCTION public._wakeapp_check_free_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid;
  v_limit integer;
  v_count integer;
  v_config_key text := TG_ARGV[0];
  v_default integer := TG_ARGV[1]::integer;
begin
  if not public._wakeapp_enforcement_enabled() then
    return NEW;
  end if;

  v_uid := NEW.created_by;
  if v_uid is null then
    return NEW;
  end if;

  if public._wakeapp_is_premium(v_uid) then
    return NEW;
  end if;

  v_limit := public._wakeapp_free_limit(v_config_key, v_default);
  if v_limit is null or v_limit <= 0 then
    return NEW;
  end if;

  execute format(
    'select count(*) from public.%I where created_by = $1',
    TG_TABLE_NAME
  ) into v_count using v_uid;

  if v_count >= v_limit then
    raise exception 'Free tier limit reached for %', TG_TABLE_NAME
      using errcode = 'P0001';
  end if;

  return NEW;
end;
$function$;

CREATE OR REPLACE FUNCTION public._wakeapp_check_habits_free_limit()
 RETURNS trigger
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare v_limit integer; v_count integer;
begin
  if not public._wakeapp_enforcement_enabled() then return NEW; end if;
  if NEW.created_by is null then return NEW; end if;
  if public._wakeapp_is_premium(NEW.created_by) then return NEW; end if;
  v_limit := public._wakeapp_free_limit('habits_free_limit', 3);
  if v_limit is null or v_limit <= 0 then return NEW; end if;
  -- FIX: ne compter que les habits ACTIVES (archived=false)
  select count(*) into v_count from public.habits
    where created_by = NEW.created_by and coalesce(archived,false) = false;
  if v_count >= v_limit then
    raise exception 'Free tier limit reached for habits' using errcode='P0001';
  end if;
  return NEW;
end; $function$;

revoke all on function public._wakeapp_is_premium(uuid) from public;
grant execute on function public._wakeapp_is_premium(uuid) to authenticated, service_role;

-- Triggers de quota gratuit (inactifs tant que server_free_limits_enforced est
-- faux ; ACTIFS en prod au 10/10/2026). Recréés seulement s'ils diffèrent de la
-- prod : sur la prod, ce bloc ne fait rien.
do $trg$
declare
  spec record;
  v_fn oid;
begin
  for spec in
    select * from (values
      ('pareto_tasks', 'trg_pareto_tasks_free_limit', '_wakeapp_check_free_limit', '(''tasks_free_limit'', ''5'')'),
      ('habits',       'trg_habits_free_limit',       '_wakeapp_check_habits_free_limit', '()'),
      ('notes',        'trg_notes_free_limit',        '_wakeapp_check_free_limit', '(''notes_free_limit'', ''50'')')
    ) as t(tbl, trg, fname, fargs)
  loop
    if to_regclass('public.' || spec.tbl) is null then continue; end if;

    select t.tgfoid into v_fn
    from pg_trigger t
    where t.tgrelid = ('public.' || spec.tbl)::regclass
      and t.tgname = spec.trg
      and not t.tgisinternal;

    if v_fn is distinct from ('public.' || spec.fname || '()')::regprocedure then
      execute format('drop trigger if exists %I on public.%I', spec.trg, spec.tbl);
      execute format(
        'create trigger %I before insert on public.%I for each row execute function public.%I%s',
        spec.trg, spec.tbl, spec.fname, spec.fargs
      );
    end if;
  end loop;
end $trg$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 6. sync_launch_entitlements (mode lancement : le client cesse de l'appeler au
--    lot L02 ; la fonction reste jusqu'au lot L15).
-- ─────────────────────────────────────────────────────────────────────────────

CREATE OR REPLACE FUNCTION public.sync_launch_entitlements()
 RETURNS user_entitlements
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO 'public'
AS $function$
declare
  v_uid uuid := auth.uid();
  v_config jsonb := '{}'::jsonb;
  v_launch_started_at timestamptz;
  v_launch_ends_at timestamptz;
  v_grandfathering_enabled boolean := true;
  v_early_discount_enabled boolean := true;
  v_discount_kind text;
  v_discount_percent integer;
  v_discount_price_id text;
  v_profile_created_at timestamptz;
  v_qualified boolean := false;
  v_existing public.user_entitlements%rowtype;
  v_result public.user_entitlements%rowtype;
begin
  if v_uid is null then
    raise exception 'Not authenticated';
  end if;

  select config_value
    into v_config
  from public.app_configs
  where config_key = 'premium'
  limit 1;

  v_config := coalesce(v_config, '{}'::jsonb);
  v_launch_started_at := nullif(v_config->>'launch_started_at', '')::timestamptz;
  v_launch_ends_at := nullif(v_config->>'launch_ends_at', '')::timestamptz;
  v_grandfathering_enabled := coalesce((v_config->>'grandfathering_enabled')::boolean, true);
  v_early_discount_enabled := coalesce((v_config->>'early_discount_enabled')::boolean, true);
  v_discount_kind := nullif(v_config->>'early_discount_kind', '');
  v_discount_percent := nullif(v_config->>'early_discount_percent', '')::integer;
  v_discount_price_id := nullif(v_config->>'early_discount_price_id', '');

  select created_at
    into v_profile_created_at
  from public.profiles
  where id = v_uid
  limit 1;

  if v_profile_created_at is not null then
    v_qualified :=
      (v_launch_started_at is null or v_profile_created_at >= v_launch_started_at)
      and (v_launch_ends_at is null or v_profile_created_at < v_launch_ends_at);
  end if;

  select *
    into v_existing
  from public.user_entitlements
  where created_by = v_uid
  limit 1;

  if not found then
    insert into public.user_entitlements (
      created_by,
      early_launch_user,
      early_launch_qualified_at,
      is_grandfathered,
      grandfather_reason,
      theme_bundle_granted,
      theme_bundle_source,
      discount_eligible,
      discount_kind,
      discount_percent,
      discount_price_id,
      badge_code
    )
    values (
      v_uid,
      v_qualified,
      case when v_qualified then coalesce(v_profile_created_at, now()) end,
      v_qualified and v_grandfathering_enabled,
      case when v_qualified and v_grandfathering_enabled then 'launch_early_user' end,
      v_qualified and v_grandfathering_enabled,
      case when v_qualified and v_grandfathering_enabled then 'launch_early_user' end,
      v_qualified and v_early_discount_enabled,
      case when v_qualified and v_early_discount_enabled then v_discount_kind end,
      case when v_qualified and v_early_discount_enabled then v_discount_percent end,
      case when v_qualified and v_early_discount_enabled then v_discount_price_id end,
      case when v_qualified then 'early_user' end
    )
    returning *
    into v_result;
  else
    update public.user_entitlements
    set
      early_launch_user = v_existing.early_launch_user or v_qualified,
      early_launch_qualified_at = coalesce(
        v_existing.early_launch_qualified_at,
        case when v_qualified then coalesce(v_profile_created_at, now()) end
      ),
      is_grandfathered = v_existing.is_grandfathered or (v_qualified and v_grandfathering_enabled),
      grandfather_reason = coalesce(
        v_existing.grandfather_reason,
        case when v_qualified and v_grandfathering_enabled then 'launch_early_user' end
      ),
      theme_bundle_granted = v_existing.theme_bundle_granted or (v_qualified and v_grandfathering_enabled),
      theme_bundle_source = coalesce(
        v_existing.theme_bundle_source,
        case when v_qualified and v_grandfathering_enabled then 'launch_early_user' end
      ),
      discount_eligible = v_existing.discount_eligible or (v_qualified and v_early_discount_enabled),
      discount_kind = coalesce(
        v_existing.discount_kind,
        case when v_qualified and v_early_discount_enabled then v_discount_kind end
      ),
      discount_percent = coalesce(
        v_existing.discount_percent,
        case when v_qualified and v_early_discount_enabled then v_discount_percent end
      ),
      discount_price_id = coalesce(
        v_existing.discount_price_id,
        case when v_qualified and v_early_discount_enabled then v_discount_price_id end
      ),
      badge_code = coalesce(
        v_existing.badge_code,
        case when v_qualified then 'early_user' end
      )
    where created_by = v_uid
    returning *
    into v_result;
  end if;

  return v_result;
end;
$function$;

grant execute on function public.sync_launch_entitlements() to authenticated;

commit;
