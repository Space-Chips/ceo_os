# Serveur : modèle de plans (lot L01)

Le serveur dit, pour chaque utilisateur, s'il est `free`, `pro` ou `god`, en un seul
appel (`get_my_access()`), et le webhook RevenueCat tient ce plan à jour.
Contrat : `_HUB/refonte_3_plans/PLAN.md` §4.1. Ce document consigne **l'état relevé de
la prod avant toute modification**, ce qui a été écrit, et ce qui est appliqué.

## 0. État

| élément | état |
|---|---|
| Relevé de la prod | fait le 10/10/2026, lecture seule |
| `20261010_1_billing_baseline.sql` | écrite, testée, **identique à la prod** ; non appliquée (inutile en prod) |
| `20261010_2_access_tiers.sql` | **appliquée en prod le 10/10/2026** (accord explicite de Timo), vérifiée : mêmes 6 comptes God qu'avant, `get_my_access()` correct, catalogue prod = base d'essai |
| Webhook (`logic.ts`, `index.ts`, tests) | `deno test` 30/30, `deno check`, `deno lint` verts ; **déployé en prod le 10/10/2026** (accord explicite de Timo) : `super-processor` **v19**, `verify_jwt = false`, code identique au dépôt. Aucun événement RevenueCat réel n'a encore traversé la v19 (premier test : achat sandbox, lot L14) |


## 1. Comment le relevé a été fait

Projet Supabase `fyjojdynapdaoinpooyd` (« CEO OS »). Accès par la CLI Supabase déjà
connectée sur la machine (`supabase db query --linked`, via l'API de management),
**SELECT uniquement** ; aucun token cherché, aucun fichier d'identifiants lu. Pour ces
lectures la CLI a initialisé son rôle de connexion temporaire `cli_login_postgres`
(comportement standard de la commande, expire en une heure). Les secrets des Edge
Functions n'ont été lus que par **nom** (jamais la valeur). Les clés SDK publiques
RevenueCat de `app_configs` sont masquées ci-dessous.

Les migrations de ce dépôt **ne sont pas suivies** par `supabase_migrations.schema_migrations`
(une seule ligne, `create_kv_table`, de février) : elles sont appliquées à la main, dans le
SQL editor ou par `supabase db query`.

## 2. État de la prod avant L01 (relevé du 10/10/2026)

### 2.1 Tables

**`billing_subscriptions`**

| # | colonne | type | null ? | défaut |
|---|---|---|---|---|
| 1 | `id` | uuid | NON | `gen_random_uuid()` |
| 2 | `created_at` | timestamp with time zone | NON | `now()` |
| 3 | `updated_at` | timestamp with time zone | NON | `now()` |
| 4 | `created_by` | uuid | NON |  |
| 5 | `status` | text | NON | `'none'::text` |
| 6 | `provider` | text | NON | `'manual'::text` |
| 7 | `external_customer_id` | text | oui |  |
| 8 | `external_subscription_id` | text | oui |  |
| 9 | `trial_ends_at` | timestamp with time zone | oui |  |
| 10 | `period_ends_at` | timestamp with time zone | oui |  |
| 11 | `product_id` | text | oui |  |
| 12 | `price_id` | text | oui |  |
| 13 | `period_starts_at` | timestamp with time zone | oui |  |
| 14 | `canceled_at` | timestamp with time zone | oui |  |
| 15 | `is_founding_plan` | boolean | NON | `false` |
| 16 | `provider_payload` | jsonb | oui |  |
| 17 | `last_synced_at` | timestamp with time zone | oui |  |

**`user_entitlements`**

| # | colonne | type | null ? | défaut |
|---|---|---|---|---|
| 1 | `id` | uuid | NON | `gen_random_uuid()` |
| 2 | `created_at` | timestamp with time zone | NON | `now()` |
| 3 | `updated_at` | timestamp with time zone | NON | `now()` |
| 4 | `created_by` | uuid | NON |  |
| 5 | `early_launch_user` | boolean | NON | `false` |
| 6 | `early_launch_qualified_at` | timestamp with time zone | oui |  |
| 7 | `is_grandfathered` | boolean | NON | `false` |
| 8 | `grandfather_reason` | text | oui |  |
| 9 | `theme_bundle_granted` | boolean | NON | `false` |
| 10 | `theme_bundle_source` | text | oui |  |
| 11 | `discount_eligible` | boolean | NON | `false` |
| 12 | `discount_kind` | text | oui |  |
| 13 | `discount_percent` | integer | oui |  |
| 14 | `discount_price_id` | text | oui |  |
| 15 | `badge_code` | text | oui |  |
| 16 | `premium_override` | boolean | NON | `false` |
| 17 | `premium_override_reason` | text | oui |  |
| 18 | `premium_override_expires_at` | timestamp with time zone | oui |  |

**`billing_webhook_events`**

| # | colonne | type | null ? | défaut |
|---|---|---|---|---|
| 1 | `id` | uuid | NON | `gen_random_uuid()` |
| 2 | `created_at` | timestamp with time zone | NON | `now()` |
| 3 | `provider` | text | NON |  |
| 4 | `event_id` | text | NON |  |
| 5 | `event_type` | text | oui |  |
| 6 | `created_by` | uuid | oui |  |
| 7 | `payload` | jsonb | NON |  |

**`app_configs`**

| # | colonne | type | null ? | défaut |
|---|---|---|---|---|
| 1 | `id` | uuid | NON | `gen_random_uuid()` |
| 2 | `created_at` | timestamp with time zone | oui | `now()` |
| 3 | `config_key` | text | oui |  |
| 4 | `config_value` | jsonb | oui |  |

Les colonnes `last_webhook_event_id`, `last_webhook_event_at`, `last_error`,
`last_error_at` de `billing_subscriptions` (migration `20260507`) **n'existent pas en
prod** — voir §3, écart n° 1.

### 2.2 Contraintes

| table | contrainte | type | définition |
|---|---|---|---|
| `app_configs` | `app_configs_pkey` | PK | `PRIMARY KEY (id)` |
| `billing_subscriptions` | `billing_subscriptions_status_check` | CHECK | `CHECK ((status = ANY (ARRAY['none'::text, 'inactive'::text, 'active'::text, 'trialing'::text, 'past_due'::text, 'canceled'::text])))` |
| `billing_subscriptions` | `billing_subscriptions_created_by_fkey` | FK | `FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE CASCADE` |
| `billing_subscriptions` | `billing_subscriptions_pkey` | PK | `PRIMARY KEY (id)` |
| `billing_webhook_events` | `billing_webhook_events_created_by_fkey` | FK | `FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE SET NULL` |
| `billing_webhook_events` | `billing_webhook_events_pkey` | PK | `PRIMARY KEY (id)` |
| `user_entitlements` | `user_entitlements_badge_code_check` | CHECK | `CHECK (((badge_code IS NULL) OR (badge_code = ANY (ARRAY['early_user'::text, 'founding_member'::text]))))` |
| `user_entitlements` | `user_entitlements_discount_kind_check` | CHECK | `CHECK (((discount_kind IS NULL) OR (discount_kind = ANY (ARRAY['percentage'::text, 'price_id'::text, 'founding_price'::text]))))` |
| `user_entitlements` | `user_entitlements_discount_percent_check` | CHECK | `CHECK (((discount_percent IS NULL) OR ((discount_percent >= 0) AND (discount_percent <= 100))))` |
| `user_entitlements` | `user_entitlements_created_by_fkey` | FK | `FOREIGN KEY (created_by) REFERENCES auth.users(id) ON DELETE CASCADE` |
| `user_entitlements` | `user_entitlements_pkey` | PK | `PRIMARY KEY (id)` |
| `user_entitlements` | `user_entitlements_created_by_key` | UNIQUE | `UNIQUE (created_by)` |

### 2.3 Index

| table | index |
|---|---|
| `app_configs` | `CREATE UNIQUE INDEX app_configs_config_key_uidx ON app_configs USING btree (config_key)` |
| `app_configs` | `CREATE UNIQUE INDEX app_configs_pkey ON app_configs USING btree (id)` |
| `billing_subscriptions` | `CREATE UNIQUE INDEX billing_subscriptions_created_by_uidx ON billing_subscriptions USING btree (created_by)` |
| `billing_subscriptions` | `CREATE INDEX billing_subscriptions_period_ends_idx ON billing_subscriptions USING btree (period_ends_at DESC)` |
| `billing_subscriptions` | `CREATE UNIQUE INDEX billing_subscriptions_pkey ON billing_subscriptions USING btree (id)` |
| `billing_subscriptions` | `CREATE INDEX billing_subscriptions_status_idx ON billing_subscriptions USING btree (status)` |
| `billing_webhook_events` | `CREATE UNIQUE INDEX billing_webhook_events_pkey ON billing_webhook_events USING btree (id)` |
| `billing_webhook_events` | `CREATE UNIQUE INDEX billing_webhook_events_provider_event_uidx ON billing_webhook_events USING btree (provider, event_id)` |
| `user_entitlements` | `CREATE INDEX user_entitlements_created_by_idx ON user_entitlements USING btree (created_by)` |
| `user_entitlements` | `CREATE UNIQUE INDEX user_entitlements_created_by_key ON user_entitlements USING btree (created_by)` |
| `user_entitlements` | `CREATE UNIQUE INDEX user_entitlements_pkey ON user_entitlements USING btree (id)` |

### 2.4 RLS et policies

RLS activée sur les quatre tables. Aucune policy d'écriture : le client ne peut rien écrire
(seul `service_role` écrit — webhook et opérations manuelles).

| table | policy | rôles | commande | USING |
|---|---|---|---|---|
| `app_configs` | `Everyone can read app configs` | {public} | SELECT | `true` |
| `app_configs` | `app_configs_select_public` | {anon,authenticated} | SELECT | `true` |
| `billing_subscriptions` | `billing_subscriptions_select_own` | {authenticated} | SELECT | `(auth.uid() = created_by)` |
| `billing_webhook_events` | `billing_webhook_events_none` | {authenticated} | SELECT | `false` |
| `user_entitlements` | `user_entitlements_select_own` | {authenticated} | SELECT | `(auth.uid() = created_by)` |

Droits de table : `anon`, `authenticated` et `service_role` ont tous les droits SQL par
défaut de Supabase sur les trois tables billing (y compris `TRUNCATE`, que RLS ne couvre
pas mais que l'API REST n'expose pas). `app_configs` : `anon`/`authenticated` n'ont plus
INSERT/UPDATE/DELETE (révoqués par `20260525_app_configs_rls.sql`) mais ont encore
`TRUNCATE`. Non modifié par L01 (voir §3, écart n° 9).

### 2.5 Triggers

| table | trigger | définition |
|---|---|---|
| `billing_subscriptions` | `trg_billing_subscriptions_updated_at` | `BEFORE UPDATE ON public.billing_subscriptions FOR EACH ROW EXECUTE FUNCTION set_billing_subscriptions_updated_at()` |
| `habits` | `trg_habits_free_limit` | `BEFORE INSERT ON public.habits FOR EACH ROW EXECUTE FUNCTION _wakeapp_check_habits_free_limit()` |
| `notes` | `trg_notes_free_limit` | `BEFORE INSERT ON public.notes FOR EACH ROW EXECUTE FUNCTION _wakeapp_check_free_limit('notes_free_limit', '50')` |
| `pareto_tasks` | `trg_pareto_tasks_free_limit` | `BEFORE INSERT ON public.pareto_tasks FOR EACH ROW EXECUTE FUNCTION _wakeapp_check_free_limit('tasks_free_limit', '5')` |
| `user_entitlements` | `trg_user_entitlements_updated_at` | `BEFORE UPDATE ON public.user_entitlements FOR EACH ROW EXECUTE FUNCTION set_user_entitlements_updated_at()` |

Les trois triggers de quota gratuit sont **actifs** : `app_configs.premium.server_free_limits_enforced = true`
(écart n° 2 avec le PLAN, qui le croyait à `false`).

### 2.6 Fonctions

| fonction | sécurité | remarque |
|---|---|---|
| `_wakeapp_is_premium(p_uid uuid) → boolean` | definer, `search_path=public` | active/trialing, ou `premium_override` non expiré, ou `is_grandfathered`. **Ne regarde pas `canceled`.** Exécutable par `anon`, `authenticated`, `service_role`. |
| `_wakeapp_enforcement_enabled() → boolean` | invoker | lit `premium.server_free_limits_enforced` |
| `_wakeapp_free_limit(p_key, p_default) → integer` | invoker | lit `premium.<clé>` |
| `_wakeapp_check_free_limit()` | definer | trigger générique (tâches, notes) |
| `_wakeapp_check_habits_free_limit()` | definer | trigger des habits (compte seulement les habits non archivées). **N'existe dans aucun fichier du dépôt** : posée à la main en prod. |
| `sync_launch_entitlements() → user_entitlements` | definer | strictement identique à `supabase_premium_launch_controls_v3.sql` |
| `set_billing_subscriptions_updated_at()`, `set_user_entitlements_updated_at()` | invoker | triggers `updated_at` |

Les corps exacts (`pg_get_functiondef`) sont reproduits dans
`supabase/migrations/20261010_1_billing_baseline.sql`. Définition de `_wakeapp_is_premium`
**avant** L01, utile pour le retour arrière (§7.3) :

```sql
create or replace function public._wakeapp_is_premium(p_uid uuid)
returns boolean language plpgsql stable security definer set search_path = public
as $$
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
$$;
```

### 2.7 `app_configs`

Ligne `global` : `{"free_launch_mode": true}`.

Ligne `premium` (créée le 20/03/2026) :

```json
{
  "billing_provider": "revenuecat",
  "ceo_free_max_duration_minutes": 60,
  "ceo_free_weekly_limit": 1,
  "early_discount_enabled": true,
  "early_discount_kind": "percentage",
  "early_discount_percent": 20,
  "early_discount_price_id": null,
  "focus_free_daily_limit": 1,
  "focus_free_max_duration_minutes": 30,
  "free_themes": [
    "carbon_system",
    "ember_protocol",
    "cloud_studio"
  ],
  "grandfathering_enabled": true,
  "habits_free_limit": 3,
  "launch_ends_at": "2026-04-20T00:00:00+02:00",
  "launch_mode_enabled": true,
  "launch_premium_labels_enabled": true,
  "launch_started_at": "2026-03-20T00:00:00+01:00",
  "notes_free_limit": 50,
  "paywall_enabled": true,
  "premium_themes": [
    "modern_desert",
    "royal_violet"
  ],
  "revenuecat_android_api_key": "",
  "revenuecat_entitlement_id": "premium",
  "revenuecat_ios_api_key": "<clé SDK publique masquée>",
  "revenuecat_offering_id": "default",
  "server_free_limits_enforced": true,
  "tasks_free_limit": 5
}
```

### 2.8 Comptes agrégés (aucune donnée personnelle)

| mesure | valeur |
|---|---|
| comptes `auth.users` | 38 |
| lignes `billing_subscriptions` | **1** — `status = inactive`, `provider = revenuecat`, `product_id = com.wakeapp.pro.monthly` (expirée le 18/08/2026) |
| `billing_subscriptions` active / trialing / canceled / past_due | 0 / 0 / 0 / 0 |
| lignes `user_entitlements` | 34 |
| `premium_override = true` | 2 (aucun avec date d'expiration) |
| `is_grandfathered = true` | 5 (dont 1 également en `premium_override`) |
| comptes premium selon `_wakeapp_is_premium` **avant** L01 | **6 sur 38** (2 par override, 5 grandfathered, 1 en commun, 0 par abonnement) |
| `billing_webhook_events` | 14 : 11 `RENEWAL`, 1 `INITIAL_PURCHASE`, 1 `CANCELLATION`, 1 `EXPIRATION` — tous `APP_STORE` / **`SANDBOX`**, 6 → 18 août 2026, produit `com.wakeapp.pro.monthly`, `entitlement_ids = ["premium"]`, `period_type = NORMAL` |

**Il n'y a aucun abonné réel en production** : la seule trace payante est une session sandbox.
La migration touche donc uniquement des comptes de test et les 6 comptes fondateurs /
grandfathered.

### 2.9 Edge Functions et secrets

| slug | nom | version | `verify_jwt` | modifiée |
|---|---|---|---|---|
| **`super-processor`** | `revenuecat-webhook` | 18 | **false** | 21/03/2026 |
| `make-server-1278e773`, `swift-action`, `grant-beta-premium`, `delete-account`, `push-notify` | — | — | true | — |

Secrets présents (noms seulement) : `REVENUECAT_WEBHOOK_AUTH`, `SERVICE_ROLE_KEY`,
`SUPABASE_SERVICE_ROLE_KEY`, `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `SUPABASE_DB_URL`,
`SUPABASE_JWKS`, `SUPABASE_PUBLISHABLE_KEYS`, `SUPABASE_SECRET_KEYS`, `APNS_*`,
`TESTFLIGHT_BETA_PREMIUM_KEY`.

Le code déployé (v18) a été téléchargé et comparé au dépôt (§3, écart n° 1). Une copie est
dans le dossier de notes partagé de la refonte (`prod_webhook_super-processor_v18.ts`).

## 3. Écarts constatés

**Aucun écart ne contredit le contrat §4.1** : `period_ends_at`, `premium_override`,
`premium_override_expires_at`, `is_grandfathered`, `product_id`, `status` existent tels que
le contrat les suppose, et les colonnes à ajouter (`tier`, `tier_override`) sont absentes.
Les écarts ci-dessous touchent des hypothèses voisines du PLAN ou du dépôt.

| # | écart | conséquence |
|---|---|---|
| 1 | **Le webhook du dépôt n'a jamais été déployé.** La prod fait tourner la v18 de mars : elle n'a ni le garde d'ordre, ni la vérification UUID / utilisateur, ni les colonnes `last_webhook_*`. Le fichier du dépôt lit et écrit 4 colonnes absentes de la prod → déployé seul, il répondrait **500 à chaque événement**. La v18 lit `SERVICE_ROLE_KEY` ; le dépôt lisait `SUPABASE_SERVICE_ROLE_KEY`. | La migration `access_tiers` ajoute ces 4 colonnes (prérequis du webhook). **Ordre obligatoire : SQL, puis webhook.** Le nouveau webhook lit `SERVICE_ROLE_KEY` puis `SUPABASE_SERVICE_ROLE_KEY` (les deux existent). |
| 2 | **`server_free_limits_enforced = true` en prod** (PLAN T5 : « inactifs, `false` »). Les triggers de quota rejettent déjà les INSERT des comptes non premium au-delà de 5 tâches / 3 habits / 50 notes. | Aucun changement de comportement pour les comptes actuels. Mais `_wakeapp_is_premium` devient « God seulement » : un compte **Pro** est soumis à ces quotas côté serveur (il n'a de toute façon pas accès aux modules). Les données déjà au-delà du quota ne sont pas touchées (le trigger ne porte que sur INSERT). À savoir pour L11 / L15. |
| 3 | `premium.launch_mode_enabled = true` alors que `launch_ends_at` (20/04/2026) est passé ; `paywall_enabled = true`. | Sans effet serveur. T9 (client) retire le mode lancement. |
| 4 | `_wakeapp_check_habits_free_limit` n'existe que dans la prod. | Reprise verbatim dans la baseline ; le trigger `habits` est re-pointé dessus si un rejeu l'avait lié à la fonction générique. Supprimée en L15. |
| 5 | Les migrations ne sont pas suivies (`schema_migrations` : 1 ligne). | Application manuelle, voir §7. |
| 6 | Ordre des fichiers : `20261010_2_access_tiers.sql` trie **avant** `20261010_1_billing_baseline.sql`. Les noms sont figés par le PLAN. | `access_tiers` refuse de s'exécuter (message explicite) si la baseline manque. En rejeu, appliquer baseline puis access_tiers. L'orchestrateur peut renommer (ex. `20261010_1_…`). |
| 7 | **L'ancien webhook comparait `period_type === 'trial'`** alors que RevenueCat envoie `TRIAL` en majuscules. | Un essai n'a jamais été enregistré `trialing` (il aurait été `active`). Corrigé (comparaison insensible à la casse). Pas visible en prod : les événements sandbox relevés sont tous `NORMAL`. |
| 8 | Les versions d'app **déjà installées** lisent `billing_subscriptions.status` : sur `canceled` elles retirent l'accès tout de suite (comme aujourd'hui). | Pas de régression, mais elles ne bénéficient pas du correctif d'annulation ; seul le client L02 (`get_my_access`) le fait. Pas d'abonné réel concerné. |
| 9 | Droits larges des rôles `anon` / `authenticated` sur les tables billing (`TRUNCATE`), et `_wakeapp_is_premium(uuid)` exécutable par `anon` (sonde « cet UUID est-il premium ? »). | Non modifié (hors périmètre), signalé pour un durcissement séparé. Les nouvelles fonctions `_wakeapp_access` / `_wakeapp_tier` sont, elles, verrouillées. |

## 4. La migration `20261010_2_access_tiers.sql`

Additive : aucune colonne, clé, fonction ni trigger supprimé.

| objet | contenu |
|---|---|
| `billing_subscriptions.tier` | `text`, `check (tier in ('pro','god'))`, nullable |
| `user_entitlements.tier_override` | `text`, `check (tier_override in ('pro','god'))`, nullable |
| `billing_subscriptions.last_webhook_event_id/at`, `last_error/_at` | prérequis du webhook (migration `20260507`, absente en prod) |
| backfill | `tier = 'god'` pour tout abonnement `com.wakeapp.pro.%` |
| `_wakeapp_access(uid) → jsonb` | interne : calcule `{tier, source, expires_at}` |
| `_wakeapp_tier(uid) → text` | `'free' \| 'pro' \| 'god'` |
| `get_my_access() → jsonb` | `{tier, source, expires_at}` pour `auth.uid()` ; `authenticated` seulement (`anon` révoqué) |
| `_wakeapp_is_premium(uid)` | `= (_wakeapp_tier(uid) = 'god')` — les triggers de quota ne sont pas touchés |
| `app_configs.premium` | + `blackout_free_daily_sessions = 1`, `blackout_free_max_minutes = 30`, `pro_themes` = valeur de `premium_themes`, `revenuecat_tiers_offering_id = 'tiers'` ; valeurs existantes jamais écrasées |

### Règle de calcul du plan (max des sources)

1. **Abonnement** : `status in ('active','trialing')`, ou `status = 'canceled'` avec
   `period_ends_at > now()`. Plan = `tier` ; si `tier` est nul (ligne écrite par l'ancien webhook),
   repli sur `product_id` : `com.wakeapp.tier.pro.%` → pro, `com.wakeapp.pro.%` → god, sinon aucun plan.
   `past_due` et `inactive` ne donnent rien.
2. **`tier_override`** non expiré → ce plan.
3. **`premium_override`** non expiré → god.
4. **`is_grandfathered`** → god.

`source` = la source de plus haut rang qui donne le plan retenu, par priorité
`subscription > override > grandfathered` ; `expires_at` = la fin de cette source (`null` = sans échéance).
Aucun plan → `{"tier":"free","source":"none","expires_at":null}`.

### Décisions de conception à connaître (précisions du contrat, pas des changements)

- **Expiration de `tier_override`** : le contrat ne prévoit pas de colonne d'expiration dédiée ;
  `tier_override` réutilise `premium_override_expires_at` (un seul « jusqu'au » par utilisateur).
- **Repli sur le produit quand `tier` est nul** : le contrat dit « null = pas d'abonnement payant ».
  Pris au pied de la lettre, un God payé via l'ancien webhook pendant l'intervalle entre la
  migration et le déploiement du nouveau deviendrait gratuit. Le repli couvre cet intervalle.
- **`_wakeapp_access` et `_wakeapp_tier` ne sont pas appelables depuis l'API** (`service_role`
  seulement) : sinon n'importe quel utilisateur connecté pourrait sonder le plan d'un autre UUID.
  `get_my_access()` ne prend aucun argument et lit `auth.uid()`.
- **`active`/`trialing` ne vérifient pas `period_ends_at`** (contrat) : un `EXPIRATION` perdu
  laisserait l'accès ouvert. RevenueCat rejoue 5 fois (5 → 80 min) puis arrête ; durcissement possible :
  tolérer l'accès tant que `period_ends_at > now() - 3 jours`.

## 5. Le webhook (`supabase/functions/revenuecat-webhook/`)

Structure : `logic.ts` (fonctions pures `deriveTier`, `deriveStatus`, `planSubscriptionUpdate`, testées)
et `index.ts` (entrées/sorties). Lu avant d'écrire : la doc RevenueCat des webhooks (types d'événements et champs, comportement des changements de
produit, livraison et idempotence).

### 5.1 Ce que dit RevenueCat et ce qu'on en fait

- `entitlement_ids` : toujours envoyé (c'est le champ singulier `entitlement_id` qui est déprécié).
  Peut être nul.
- **`PRODUCT_CHANGE` part quand le changement est demandé, pas quand il prend effet ; il est
  informatif. `product_id` y est l'ancien produit, `new_product_id` la cible, `expiration_at_ms` l'ancienne
  période.** C'est le `RENEWAL` qui suit qui porte le nouveau produit quand Apple l'applique.
- Apple : une **montée** de niveau (Pro → God) est immédiate ; une **descente** (God → Pro) s'applique
  au renouvellement ; deux produits de même niveau et de durées différentes → au renouvellement.
- `CANCELLATION` : annulation **ou remboursement** ; l'accès se retire à l'`EXPIRATION`.
- `period_type` : `TRIAL | INTRO | NORMAL | PROMOTIONAL | PREPAID`, en majuscules.
- `SUBSCRIPTION_PAUSED` (Google Play) : « ne pas révoquer l'accès sur cet événement ».

### 5.2 Comportement par événement

| événement | statut écrit | plan (`tier`) | période (`period_ends_at`) |
|---|---|---|---|
| `INITIAL_PURCHASE`, `RENEWAL`, `UNCANCELLATION`, `SUBSCRIPTION_EXTENDED`, `REFUND_REVERSED`, `NON_RENEWING_PURCHASE` | `trialing` si `period_type = TRIAL`, sinon `active` | entitlements (`premium` → god, `pro` → pro), repli `product_id` | `expiration_at_ms` |
| `CANCELLATION`, `SUBSCRIPTION_PAUSED` | `canceled` | conservé | `expiration_at_ms` — **l'accès reste jusqu'à cette date** (côté base) |
| `EXPIRATION` | `inactive` | consigné | `expiration_at_ms` |
| `BILLING_ISSUE` | `past_due` | consigné | `expiration_at_ms` |
| `PRODUCT_CHANGE` | **inchangé** | **monte seulement** (Pro → God, tout de suite) ; descente / même plan : ignoré, le `RENEWAL` suivant s'en charge | inchangée |
| `TEST`, `TRANSFER`, `EXPERIMENT_ENROLLMENT`, `INVOICE_ISSUANCE`, `TEMPORARY_ENTITLEMENT_GRANT`, types inconnus | **aucune écriture** (l'événement reste dans `billing_webhook_events`) | — | — |

Plan inconnu (entitlement et produit inconnus) : `tier` n'est pas écrasé, `last_error` consigne le cas.

Changements de comportement par rapport à la v18 / au dépôt, tous motivés par la doc :
`period_type` insensible à la casse ; types inconnus **ne donnent plus `active`** ; `SUBSCRIPTION_PAUSED`
ne retire plus l'accès ; `canceled_at` retombe sur la date de l'événement ; en cas d'échec d'écriture,
le secours n'écrit plus `status = 'inactive'` ni un marqueur d'ordre daté de « maintenant » (il aurait
retiré l'accès d'un abonné sur une panne passagère et fait classer « périmées » les rejeux de RevenueCat) :
il ne consigne que `last_error`. Une lecture d'abonnement en erreur répond 500 au lieu de décider à
l'aveugle. `BILLING_ISSUE` reste `past_due` donc sans accès, comme avant (RevenueCat peut garder
l'accès pendant une période de grâce Apple ; non traité ici).

### 5.3 Tests

- `supabase/functions/revenuecat-webhook/logic_test.ts` — 30 tests : achat Pro, achat God, essai,
  upgrade (avec et sans `PRODUCT_CHANGE`), downgrade, changement de durée, annulation avec période
  restante, annulation en essai, réactivation, expiration, problème de paiement, entitlement inconnu,
  événements ignorés.
  ```bash
  deno test supabase/functions/revenuecat-webhook/
  ```
  Le fichier n'utilise que `Deno.test` et `node:assert/strict`. Gates passées avec Deno 2.9.7 :
  `deno test` (30 / 30, typage strict), `deno check index.ts logic.ts logic_test.ts` (exit 0, contre les types
  réels de `@supabase/supabase-js` 2.117.3), `deno lint` (exit 0).
- Aucun test ne couvre le déploiement lui-même : voir §6.

### 5.4 Déploiement

Le slug déployé est **`super-processor`**, le dossier s'appelle `revenuecat-webhook`. Aucun
`supabase/config.toml` dans le dépôt ; la CLI déploie sous le nom du dossier. On copie donc la
fonction sous le bon nom dans un dossier temporaire (la commande ne touche pas au dépôt) :

```bash
D="$(mktemp -d)" && mkdir -p "$D/supabase/functions/super-processor" \
  && cp supabase/functions/revenuecat-webhook/index.ts supabase/functions/revenuecat-webhook/logic.ts \
        "$D/supabase/functions/super-processor/" \
  && supabase functions deploy super-processor \
       --project-ref fyjojdynapdaoinpooyd --no-verify-jwt --use-api --workdir "$D"
```

`--no-verify-jwt` est indispensable : RevenueCat n'envoie pas de JWT Supabase ; l'authentification
est le secret `REVENUECAT_WEBHOOK_AUTH` (en-tête `Authorization: Bearer …`), vérifié par la fonction.
`--use-api` évite Docker. La fonction garde son URL (le slug ne change pas), donc la configuration du
webhook côté RevenueCat ne bouge pas (le champ `name` de la fonction devient `super-processor`, cosmétique). **Ne pas déployer avant
d'avoir appliqué `access_tiers.sql`.** Déjà exécuté le 10/10/2026 : voir le journal §7.4.

Après déploiement : `supabase functions list` montre `super-processor` en **version 19** (la v18 était l'ancienne),
`verify_jwt = false`, `ACTIVE`. `curl -i -X POST <url>` sans en-tête doit répondre **401** et un GET **405** — la v18
répond de même, donc ces deux appels prouvent seulement que la fonction démarre (variables d'environnement lues), pas
que la nouvelle version tourne. Un vrai événement de bout en bout se vérifie par un achat sandbox (lot L14) puis, dans
le SQL editor :
`select status, tier, product_id, period_ends_at, last_error from billing_subscriptions order by updated_at desc limit 3;`.

## 6. Ce qui a été vérifié, et comment

Sur un Postgres 17 **jetable** local (rôles `anon`/`authenticated`/`service_role`, `auth.users` et
`auth.uid()` simulés) — jamais sur la prod :

| vérification | résultat |
|---|---|
| Baseline jouée 2 fois (idempotence) | aucune erreur |
| Catalogue après baseline comparé à celui de la prod (colonnes, contraintes, index, policies, RLS, triggers, 8 définitions de fonctions) | **identique sur les 7 axes** (46 colonnes, 12 contraintes, 11 index, 5 policies, 4 RLS, 5 triggers, 8 fonctions) |
| Contrôle du comparateur : index, policy supprimés et trigger `habits` mal lié, puis baseline rejouée | dérive détectée, puis réparée |
| `access_tiers` jouée 2 fois, sur des lignes « héritées » sans `tier` | aucune erreur ; backfill : produits `com.wakeapp.pro.*` → `god` |
| Catalogue après `access_tiers` vs prod | seules différences : les 6 colonnes et 2 contraintes ajoutées |
| Matrice des plans : 23 cas (abonnement actif / essai / annulé avec période restante / annulé échu / `past_due` / `inactive` / `none`, `tier` nul avec repli produit pro / god / inconnu, `tier_override` actif / expiré / daté, `premium_override` actif / expiré / daté, `is_grandfathered`, cumuls) | **23 / 23 conformes** (`tier` et `source`) |
| `_wakeapp_is_premium(u) = (_wakeapp_tier(u) = 'god')` pour tous les comptes de test | 0 incohérence |
| `get_my_access()` appelé en `authenticated` (JSON exact) | `{"tier":"pro","source":"subscription","expires_at":…}`, `god/override`, `god/grandfathered` (`expires_at` nul), `free/none`, `god/subscription` |
| Droits | `anon` : refusé sur `get_my_access` et `_wakeapp_tier` ; `authenticated` : refusé sur `_wakeapp_tier` / `_wakeapp_access`, autorisé sur `get_my_access` ; `service_role` : autorisé |
| Triggers de quota existants, `server_free_limits_enforced = true` | 4ᵉ habit refusée pour free et pour Pro, acceptée pour God, God annulé avec période restante et essai ; refusée pour un annulé échu |
| Config : clés ajoutées, `premium_themes` conservé, réglage manuel (`blackout_free_daily_sessions = 2`) conservé après rejeu, ligne `global` intacte | conforme |
| Garde : `access_tiers` sur une base sans baseline | refuse avec un message explicite |
| `logic_test.ts` : 30 tests | **30 / 30** (exécutés sous Node 24 avec un équivalent de `Deno.test`, voir §8) |
| 6 mutations de `logic.ts` (annulation = coupure, `trial` sensible à la casse, downgrade immédiat, repli produit inversé, `premium` ≠ god, types inconnus = `active`) | chacune fait échouer des tests |
| `index.ts` avec un client Supabase factice : 401 / 405 / 400 / 404, journal, dedupe, stale, ignoré, upsert, échecs d'écriture et de lecture | **17 / 17** |
| Parcours complet webhook → base → `get_my_access()` : achat Pro, upgrade, RENEWAL God, demande de downgrade ignorée, annulation (accès conservé), réactivation, RENEWAL Pro, annulation, expiration, essai God, annulation d'essai, remboursement (`expiration_at_ms` passé) | plan et accès conformes à chaque étape (Pro → God → God → God → God → God → Pro → Pro → **free** → God → God → **free**) |

Sur la prod (lecture seule) : toutes les définitions et comptes du §2 ; **aucune écriture**.

## 7. Application en production

### 7.1 Ordre

1. `20261010_1_billing_baseline.sql` : **inutile en prod** (identique à l'existant, prouvé §6) ; à
   rejouer seulement pour reconstruire une base.
2. `20261010_2_access_tiers.sql` : colonnes, fonctions, config. Commande, une fois l'accord obtenu :
   ```bash
   supabase db query --linked --workdir <dossier lié> -f supabase/migrations/20261010_2_access_tiers.sql
   ```
   (ou collage dans le SQL editor).
3. Déploiement du webhook (§5.4). Les deux étapes 2 et 3 sont faites (journal §7.4).

### 7.2 Vérifications après application

```sql
-- 1. colonnes et fonctions en place
select column_name from information_schema.columns
 where table_schema='public' and table_name='billing_subscriptions'
   and column_name in ('tier','last_webhook_event_id','last_webhook_event_at','last_error','last_error_at');   -- 5 lignes
select proname from pg_proc where pronamespace='public'::regnamespace
   and proname in ('_wakeapp_access','_wakeapp_tier','get_my_access');                                       -- 3 lignes

-- 2. mêmes comptes premium qu'avant (avant : 6 sur 38)
select count(*) filter (where public._wakeapp_is_premium(id)) as god from auth.users;                        -- 6
select public._wakeapp_tier(id) as tier, count(*) from auth.users group by 1 order by 1;                     -- free 32 / god 6

-- 3. get_my_access en tant qu'utilisateur connecté (compte fondateur, puis compte sans rien).
--    ATTENTION : poser l'uid AVANT « set local role authenticated », sinon la RLS filtre le
--    sous-SELECT, l'uid reste vide et la fonction répond « free » pour tout le monde.
begin;
  select set_config('request.jwt.claim.sub',
    (select created_by::text from public.user_entitlements where premium_override limit 1), true);
  set local role authenticated;
  select public.get_my_access();      -- {"tier":"god","source":"override","expires_at":null}
rollback;
begin;
  select set_config('request.jwt.claim.sub',
    (select u.id::text from auth.users u
      where not exists (select 1 from public.user_entitlements e where e.created_by=u.id
                          and (e.premium_override or e.is_grandfathered or e.tier_override is not null))
        and not exists (select 1 from public.billing_subscriptions b where b.created_by=u.id)
      limit 1), true);
  set local role authenticated;
  select public.get_my_access();      -- {"tier":"free","source":"none","expires_at":null}
rollback;

-- 4. droits : anon ne peut pas appeler get_my_access, authenticated ne peut pas appeler _wakeapp_tier
begin; set local role anon;          select public.get_my_access();                            rollback;   -- permission denied
begin; set local role authenticated; select public._wakeapp_tier(gen_random_uuid());           rollback;   -- permission denied
```

### 7.3 Retour arrière

Tout est additif, donc le retour arrière est sûr et sans perte :

```sql
begin;
  -- rétablir l'ancienne définition (voir §2.6), puis :
  -- (coller ici la définition de _wakeapp_is_premium de §2.6)
  drop function if exists public.get_my_access();
  drop function if exists public._wakeapp_tier(uuid);
  drop function if exists public._wakeapp_access(uuid);
  -- les colonnes tier / tier_override / last_webhook_* sont inertes, on peut les laisser.
commit;
```
Le webhook se rétablit en le redéployant depuis la copie `prod_webhook_super-processor_v18.ts`
(dossier de notes partagé) ; les colonnes ajoutées sont ignorées par la v18.

### 7.4 Journal d'application

**Lectures (SELECT uniquement)** : catalogue des 4 tables, fonctions et triggers, `app_configs`, agrégats, événements webhook,
Edge Functions (liste, code de `super-processor` téléchargé, noms de secrets).

**10/10/2026 — application de `20261010_2_access_tiers.sql`.** Accord explicite de Timo (question posée dans la session après
affichage du SQL complet, réponse « Oui, applique-le »). Le fichier appliqué est celui du commit `5a66f71a`
(sha256 `4c6e4e615f9313e3525b39ca92ced453b2e9e719402e8ef0e9f8ce52fa0032c5`), par :

```bash
supabase db query --linked -f supabase/migrations/20261010_2_access_tiers.sql
```

Résultat : exécuté sans erreur. Pré-contrôle juste avant (06:06 UTC) : 38 comptes, **6 premium**, 17 colonnes sur
`billing_subscriptions`, 0 fonction de plan.

Vérifications après application (sorties réelles) :

| vérification | résultat |
|---|---|
| Objets créés | 6 colonnes (`tier`, `last_webhook_event_id/at`, `last_error/_at`, `tier_override`), 2 contraintes `check`, 3 fonctions (`_wakeapp_access`, `_wakeapp_tier`, `get_my_access`) |
| Comptes premium avant / après | **6 sur 38 → 6 sur 38** ; `_wakeapp_tier` : `free` 32, `god` 6 ; sources : `override` 2, `grandfathered` 4 |
| Incohérences `_wakeapp_tier` ↔ `_wakeapp_access` ↔ `_wakeapp_is_premium` sur les 38 comptes | 0 |
| `get_my_access()` en rôle `authenticated`, compte fondateur (override) | `{"tier": "god", "source": "override", "expires_at": null}` |
| idem, compte grandfathered seul | `{"tier": "god", "source": "grandfathered", "expires_at": null}` |
| idem, compte sans abonnement ni override | `{"tier": "free", "source": "none", "expires_at": null}` |
| idem, compte à l'abonnement sandbox expiré | `{"tier": "free", "source": "none", "expires_at": null}` |
| Droits | `anon` → `get_my_access` : *permission denied* ; `authenticated` → `_wakeapp_tier` et `_wakeapp_access` : *permission denied* ; `service_role` → `_wakeapp_tier` : `free` |
| Backfill | la ligne billing (`inactive`, `com.wakeapp.pro.monthly`) a `tier = god` |
| `app_configs.premium` | 25 → 29 clés ; `blackout_free_daily_sessions = 1`, `blackout_free_max_minutes = 30`, `pro_themes = ["modern_desert","royal_violet"]`, `revenuecat_tiers_offering_id = "tiers"` ; `premium_themes`, `paywall_enabled`, `server_free_limits_enforced` inchangés ; ligne `global` intacte ; 2 lignes `app_configs` |
| Catalogue prod après application comparé à la base d'essai après `access_tiers` | **identique sur 8 axes** : 52 colonnes, 14 contraintes, 11 index, 5 policies, 4 RLS, 5 triggers, 11 fonctions (corps compris), 15 droits d'exécution |

Une première série de tests `get_my_access()` avait renvoyé `free` pour un compte God : c'était la méthode (un sous-SELECT exécuté
*après* `set local role authenticated`, donc filtré par la RLS, avant que l'uid soit posé), pas la fonction ; refaite en posant
l'uid avant le changement de rôle (lignes ci-dessus). Aucun UUID n'est consigné.

**10/10/2026 — déploiement du webhook.** Second accord explicite de Timo (commande affichée, réponse « Oui, déploie-le »), exécutée
depuis le dépôt propre au commit `5b65cacd` (`index.ts` sha256 `d56bdce3…0a03`, `logic.ts` sha256 `3ab33c3b…9d01`) :

```bash
D="$(mktemp -d)" && mkdir -p "$D/supabase/functions/super-processor" \
  && cp supabase/functions/revenuecat-webhook/index.ts supabase/functions/revenuecat-webhook/logic.ts \
        "$D/supabase/functions/super-processor/" \
  && supabase functions deploy super-processor \
       --project-ref fyjojdynapdaoinpooyd --no-verify-jwt --use-api --workdir "$D"
```

| vérification | résultat |
|---|---|
| Sortie de la CLI | `Deployed Functions.` (exit 0) |
| `supabase functions list` | `super-processor` : `ACTIVE`, **version 19** (était 18), `verify_jwt = false`, mise à jour le 10/10/2026 06:32 UTC |
| Code servi == dépôt | `supabase functions download` : `index.ts` et `logic.ts` identiques octet pour octet (sha256) |
| Sondes sans secret | `POST` sans en-tête → **401** ; `POST` avec mauvais secret → **401** ; `GET` → **405** (la fonction démarre, ses variables d'environnement sont lues) |

Le champ `name` de la fonction passe de `revenuecat-webhook` à `super-processor` (cosmétique : l'URL est construite sur le slug,
inchangé ; la configuration du webhook côté RevenueCat n'a pas à bouger). Les autres Edge Functions n'ont pas été touchées.

**Non fait.** `20261010_1_billing_baseline.sql` non appliquée (identique à l'existant). Aucun événement RevenueCat réel n'a traversé la v19.
Aucune autre écriture en production.


**10/10/2026 — orchestrateur, après revue de L01, avec le oui de Timo :**
`20261010_3_lock_is_premium.sql` appliquée (`supabase db query --linked -f …`).
`_wakeapp_is_premium(uuid)` n'est plus exécutable que par `postgres` et
`service_role` (ACL relue après application). Contrôle : les deux fonctions de
trigger `_wakeapp_check_free_limit` et `_wakeapp_check_habits_free_limit` sont
SECURITY DEFINER, propriété de `postgres`, et `postgres` garde le droit d'exécution
→ les quotas continuent de s'appliquer. `anon` et `authenticated` : refusés.

**10/10/2026 — orchestrateur, décision D5 de Timo, avec son oui :**
`20261010_4_rank_hours_completed_only.sql` appliquée. `refresh_user_gamification`
ne somme plus que les sessions Blackout `completed = true` (vérifié par
`pg_get_functiondef` après application). Impact mesuré avant : 4 sessions
abandonnées / 150 min retirées, heures max par compte 23 h avant comme après →
aucun rang modifié.

**10/10/2026 — orchestrateur, avec le oui de Timo :**
`20261010_5_rank_criteria_blackout_live.sql` appliquée. Constat : la prod faisait
encore tourner la version Focus de `refresh_user_gamification` (20260726) ; la
version Blackout (20260817) n'avait jamais été appliquée. Vérifié après
application (`pg_get_functiondef`) : Bronze = une session Blackout terminée,
Platinum 60 h, plus aucune condition Focus pour Bronze, minutes Blackout =
`completed = true` (D5). Impact simulé avant : 8 comptes Asleep → Bronze à leur
prochain rafraîchissement.

## 8. Limites de la vérification

- Deno a été installé sur la machine (accord de Timo, `brew install deno`, 2.9.7) pour lancer les gates ; le premier passage
  a d'ailleurs révélé une erreur de typage dans `logic_test.ts`, absente de l'exécution Node, corrigée.
  Commande de référence : `deno test supabase/functions/revenuecat-webhook/`.
- Aucun événement RevenueCat réel n'a traversé la fonction déployée : le premier se produira à l'achat sandbox du lot L14.
  Le contrat de l'événement `PRODUCT_CHANGE` / `RENEWAL` suit la doc RevenueCat ; la doc ne précise pas les `entitlement_ids`
  portés par un `PRODUCT_CHANGE` — le code n'en dépend pas (voir `logic_test.ts`, « même si RevenueCat n'envoyait que les
  entitlements du nouveau produit »).
- Cas non tranché par la doc RevenueCat : le **remboursement**. Un remboursement arrive en `CANCELLATION` ; le code
  garde l'accès jusqu'à `expiration_at_ms`. Si RevenueCat y met la date du remboursement (passée), l'accès se coupe
  tout seul (cas simulé) ; sinon l'accès durerait jusqu'à la fin de la période. À confirmer en sandbox (L14).
- Les tests SQL ont tourné sur Postgres 17.10 (Homebrew) ; la prod est en 17.6. Aucune fonctionnalité spécifique à une
  version n'est utilisée.
- Le banc d'essai (base jetable, comparateur de catalogue, harnais `index.ts`, parcours complet) est conservé dans le
  dossier de notes partagé (`L01_harness/`), hors dépôt.
