-- 20261010_2_access_tiers.sql
--
-- MODÈLE DE PLANS : free | pro | god — le serveur est la source de vérité.
-- Lot L01 de la refonte 3 plans ; contrat : _HUB/refonte_3_plans/PLAN.md §4.1.
--
-- CE QUE FAIT CE FICHIER (additif : rien n'est supprimé, ni colonne, ni clé, ni
-- trigger — le nettoyage est le lot L15) :
--   1. billing_subscriptions.tier        'pro' | 'god' | null
--      user_entitlements.tier_override   'pro' | 'god' | null
--   2. _wakeapp_tier(uid)  → 'free' | 'pro' | 'god'
--      get_my_access()     → { tier, source, expires_at }  (un seul aller-retour)
--   3. _wakeapp_is_premium(uid) := (_wakeapp_tier(uid) = 'god')
--      → les triggers de quota existants continuent de marcher, sans les toucher.
--   4. Backfill : tier = 'god' pour les abonnements com.wakeapp.pro.*
--   5. app_configs.premium : clés blackout_free_*, pro_themes, offering « tiers »
--
-- ORDRE D'APPLICATION : 20261010_1_billing_baseline.sql d'abord (les préfixes _1 / _2
-- garantissent l'ordre). Garde : ce fichier refuse de s'exécuter si la baseline manque.
--
-- ORDRE EN PROD : ce SQL, PUIS le déploiement du webhook (le nouveau webhook écrit
-- tier et les colonnes last_webhook_* ; sans elles il répond 500 à chaque événement).
--
-- Rejouable sans effet : colonnes if not exists, contraintes conditionnelles,
-- create or replace, config fusionnée sans écraser l'existant.

begin;

-- ─────────────────────────────────────────────────────────────────────────────
-- 0. Garde : la baseline doit être passée
-- ─────────────────────────────────────────────────────────────────────────────
do $$
begin
  if to_regclass('public.billing_subscriptions') is null
     or to_regclass('public.user_entitlements') is null
     or to_regclass('public.app_configs') is null then
    raise exception
      'Appliquer 20261010_1_billing_baseline.sql avant 20261010_2_access_tiers.sql';
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 1. Colonnes
-- ─────────────────────────────────────────────────────────────────────────────

-- tier : le plan que l'abonnement donne. Écrit par le webhook RevenueCat.
-- Les 4 colonnes last_* viennent de 20260507_add_billing_subscription_observability.sql,
-- jamais appliqué en prod (relevé du 10/10/2026 : colonnes absentes). Le webhook
-- les lit et les écrit : elles sont donc un PRÉREQUIS de son déploiement.
alter table public.billing_subscriptions
  add column if not exists tier text,
  add column if not exists last_webhook_event_id text,
  add column if not exists last_webhook_event_at timestamptz,
  add column if not exists last_error text,
  add column if not exists last_error_at timestamptz;

-- tier_override : plan forcé à la main (comptes de test, geste commercial).
-- Son expiration est premium_override_expires_at (colonne partagée avec
-- premium_override : un seul « jusqu'au » par utilisateur, pas de colonne en plus
-- par rapport au contrat §4.1).
alter table public.user_entitlements
  add column if not exists tier_override text;

do $$
begin
  if not exists (select 1 from pg_constraint
                 where conname = 'billing_subscriptions_tier_check'
                   and conrelid = 'public.billing_subscriptions'::regclass) then
    alter table public.billing_subscriptions
      add constraint billing_subscriptions_tier_check
      check (tier is null or tier in ('pro', 'god'));
  end if;

  if not exists (select 1 from pg_constraint
                 where conname = 'user_entitlements_tier_override_check'
                   and conrelid = 'public.user_entitlements'::regclass) then
    alter table public.user_entitlements
      add constraint user_entitlements_tier_override_check
      check (tier_override is null or tier_override in ('pro', 'god'));
  end if;
end $$;

-- ─────────────────────────────────────────────────────────────────────────────
-- 2. Backfill : les abonnements existants sont des God
--    (T1 : les produits com.wakeapp.pro.* deviennent les produits God).
-- ─────────────────────────────────────────────────────────────────────────────
update public.billing_subscriptions
set tier = 'god'
where tier is null
  and product_id like 'com.wakeapp.pro.%';

-- ─────────────────────────────────────────────────────────────────────────────
-- 3. Résolution du plan
-- ─────────────────────────────────────────────────────────────────────────────

-- Détail de l'accès d'un utilisateur : { tier, source, expires_at }.
-- Interne (verrouillée plus bas) : _wakeapp_tier et get_my_access en dérivent.
--
-- Règle (max des sources) :
--   • abonnement  : status active|trialing, OU canceled avec période non échue
--                   (une annulation ne coupe pas avant la fin de la période payée)
--   • tier_override non expiré
--   • premium_override non expiré  = god
--   • is_grandfathered             = god
--
-- tier NULL sur un abonnement payant (ligne écrite par l'ancien webhook avant son
-- remplacement) : repli sur le product_id — com.wakeapp.tier.pro.* = pro,
-- com.wakeapp.pro.* = god. Produit inconnu : pas de plan (free), et le webhook
-- consigne le cas dans last_error.
--
-- source : la source de plus haut rang qui donne le plan retenu, par priorité
-- subscription > override > grandfathered. expires_at : la fin de CETTE source
-- (null = sans échéance).
create or replace function public._wakeapp_access(p_user uuid)
returns jsonb
language plpgsql
stable
security definer
set search_path = public
as $$
declare
  v_sub_tier text;
  v_sub_end timestamptz;
  v_ovr_tier text;
  v_ovr_premium boolean := false;
  v_ovr_end timestamptz;
  v_grandfathered boolean := false;
  v_ovr_live boolean;
  v_rank_sub int := 0;
  v_rank_ovr int := 0;
  v_rank_gf int := 0;
  v_best int;
  v_names text[] := array['free', 'pro', 'god'];
begin
  if p_user is null then
    return jsonb_build_object('tier', 'free', 'source', 'none', 'expires_at', null);
  end if;

  select
    coalesce(
      s.tier,
      case
        when s.product_id like 'com.wakeapp.tier.pro.%' then 'pro'
        when s.product_id like 'com.wakeapp.pro.%' then 'god'
      end
    ),
    s.period_ends_at
  into v_sub_tier, v_sub_end
  from public.billing_subscriptions s
  where s.created_by = p_user
    and (
      s.status in ('active', 'trialing')
      or (s.status = 'canceled' and s.period_ends_at > now())
    )
  limit 1;

  select
    e.tier_override,
    coalesce(e.premium_override, false),
    e.premium_override_expires_at,
    coalesce(e.is_grandfathered, false)
  into v_ovr_tier, v_ovr_premium, v_ovr_end, v_grandfathered
  from public.user_entitlements e
  where e.created_by = p_user
  limit 1;

  v_ovr_live := v_ovr_end is null or v_ovr_end > now();

  v_rank_sub := case v_sub_tier when 'god' then 2 when 'pro' then 1 else 0 end;
  v_rank_ovr := greatest(
    case when v_ovr_live then
      case v_ovr_tier when 'god' then 2 when 'pro' then 1 else 0 end
    else 0 end,
    case when v_ovr_live and v_ovr_premium then 2 else 0 end
  );
  v_rank_gf := case when v_grandfathered then 2 else 0 end;

  v_best := greatest(v_rank_sub, v_rank_ovr, v_rank_gf);

  if v_best = 0 then
    return jsonb_build_object('tier', 'free', 'source', 'none', 'expires_at', null);
  end if;

  if v_rank_sub = v_best then
    return jsonb_build_object(
      'tier', v_names[v_best + 1], 'source', 'subscription', 'expires_at', v_sub_end);
  elsif v_rank_ovr = v_best then
    return jsonb_build_object(
      'tier', v_names[v_best + 1], 'source', 'override', 'expires_at', v_ovr_end);
  else
    return jsonb_build_object(
      'tier', v_names[v_best + 1], 'source', 'grandfathered', 'expires_at', null);
  end if;
end;
$$;

create or replace function public._wakeapp_tier(p_user uuid)
returns text
language sql
stable
security definer
set search_path = public
as $$
  select public._wakeapp_access(p_user) ->> 'tier'
$$;

-- RPC du client : le plan de l'utilisateur connecté, en un aller-retour.
create or replace function public.get_my_access()
returns jsonb
language sql
stable
security definer
set search_path = public
as $$
  select public._wakeapp_access(auth.uid())
$$;

-- Compat : les triggers de quota (habits / notes / pareto_tasks) appellent
-- _wakeapp_is_premium ; désormais « premium » veut dire « God ». Le create or
-- replace conserve les droits d'exécution existants.
create or replace function public._wakeapp_is_premium(p_uid uuid)
returns boolean
language sql
stable
security definer
set search_path = public
as $$
  select public._wakeapp_tier(p_uid) = 'god'
$$;

-- Droits. _wakeapp_access / _wakeapp_tier acceptent un uuid quelconque : ils ne
-- sont PAS appelables depuis l'API (un utilisateur pourrait sonder le plan d'un
-- autre). Les fonctions security definer qui les appellent s'exécutent en tant
-- que propriétaire et n'ont pas besoin de ce droit.
revoke all on function public._wakeapp_access(uuid) from public, anon, authenticated;
grant execute on function public._wakeapp_access(uuid) to service_role;

revoke all on function public._wakeapp_tier(uuid) from public, anon, authenticated;
grant execute on function public._wakeapp_tier(uuid) to service_role;

revoke all on function public.get_my_access() from public, anon;
grant execute on function public.get_my_access() to authenticated, service_role;

-- ─────────────────────────────────────────────────────────────────────────────
-- 4. app_configs.premium — clés ajoutées, jamais écrasées
--    (les valeurs déjà présentes l'emportent : un rejeu ne défait pas un réglage)
--    premium_themes est conservé tel quel : les versions déjà installées le lisent.
-- ─────────────────────────────────────────────────────────────────────────────
update public.app_configs
set config_value = jsonb_build_object(
      'blackout_free_daily_sessions', 1,
      'blackout_free_max_minutes', 30,
      'pro_themes', coalesce(config_value -> 'premium_themes', '[]'::jsonb),
      'revenuecat_tiers_offering_id', 'tiers'
    ) || coalesce(config_value, '{}'::jsonb)
where config_key = 'premium';

commit;
