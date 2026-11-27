# L01 — Serveur : modèle de plans (SQL + webhook)

Modèle : **Sonnet** · Vague 1 · Dépend de : rien · Bloque : la recette L14
(le client L02 code contre le contrat §4.1, pas contre ta mise en prod).

## Avant tout

1. Lis `_HUB/refonte_3_plans/PLAN.md` en entier, en particulier §2.2, §2.3, §3.1
   (T1, T3, T9, T10), §4.1, §4.4, §6 et §7.
2. Projet Supabase : ref `fyjojdynapdaoinpooyd`. Si tu n'as pas d'accès direct à la
   base (CLI connectée ou token de management), **ne cherche pas de token dans
   l'historique** : donne à Timo les requêtes exactes à coller dans le SQL editor,
   et travaille à partir de ce qu'il te renvoie.

## Objectif

Le serveur sait dire, pour chaque utilisateur, s'il est `free`, `pro` ou `god`, en
un seul appel, et le webhook RevenueCat tient ce plan à jour correctement.

## Possède (seuls fichiers que tu modifies)

- `supabase/migrations/20261010_1_billing_baseline.sql` (nouveau)
- `supabase/migrations/20261010_2_access_tiers.sql` (nouveau)
- `supabase/functions/revenuecat-webhook/**`
- `docs/SERVER_ACCESS_TIERS.md` (nouveau : état relevé + ce qui a été appliqué)

Rien dans `lib/`. Rien dans `test/` Flutter.

## Étapes

### 1. Relever la vérité de la prod (lecture seule)

Obtiens et consigne dans `docs/SERVER_ACCESS_TIERS.md` :
- la définition réelle (colonnes, types, contraintes, index, RLS) de
  `billing_subscriptions`, `user_entitlements`, `billing_webhook_events`, `app_configs` ;
- les définitions de `_wakeapp_is_premium`, `_wakeapp_enforcement_enabled`,
  `_wakeapp_free_limit`, `_wakeapp_check_free_limit`,
  `_wakeapp_check_habits_free_limit` (si elle existe), `sync_launch_entitlements`,
  et la liste des triggers qui les utilisent ;
- les lignes `app_configs` `premium` et `global` ;
- des comptes agrégés, sans données personnelles :
  `billing_subscriptions` par `status` × `product_id` ; nombre de
  `user_entitlements` avec `premium_override = true` ; nombre de `is_grandfathered = true`.

Exemple de requête de définition :
```sql
select pg_get_functiondef(p.oid) from pg_proc p
join pg_namespace n on n.oid = p.pronamespace
where n.nspname = 'public' and p.proname like '\_wakeapp%';
```

**Si la prod contredit le contrat §4.1** (colonne absente, `period_ends_at`
inexistant, etc.), arrête-toi et signale-le avant d'écrire la migration.

### 2. Baseline billing

`20261010_1_billing_baseline.sql` recrée **de façon idempotente** (`create table if
not exists`, `create or replace`, `drop policy if exists` + `create policy`) l'état
réel relevé à l'étape 1 pour les tables billing, afin qu'un rejeu des migrations
reconstruise la base. Ce fichier ne change rien à une base qui a déjà ces objets.

### 3. Migration des plans

`20261010_2_access_tiers.sql`, exactement selon §4.1 :
- `billing_subscriptions.tier` (check `pro|god`, nullable) ;
- `user_entitlements.tier_override` (check `pro|god`, nullable) ;
- `_wakeapp_tier(p_user uuid) returns text` : renvoie le plus haut de —
  abonnement dont `status in ('active','trialing')`, **ou** `status = 'canceled'`
  avec une fin de période dans le futur ; `tier_override` non expiré ;
  `premium_override` non expiré (= god) ; `is_grandfathered` (= god). Sinon `free`.
  `security definer`, `set search_path = public`, `stable`.
- `get_my_access() returns jsonb` : `{tier, source, expires_at}` pour `auth.uid()`,
  `security definer`, `grant execute ... to authenticated`, révoqué pour `anon`.
- `_wakeapp_is_premium(uid)` redéfinie comme `_wakeapp_tier(uid) = 'god'`
  (les triggers existants continuent de marcher).
- backfill : `tier = 'god'` pour toute ligne existante dont le `product_id`
  commence par `com.wakeapp.pro.` ;
- `app_configs` (ligne `premium`, fusion jsonb, sans écraser les autres clés) :
  `blackout_free_daily_sessions = 1`, `blackout_free_max_minutes = 30`,
  `pro_themes` = la valeur actuelle de `premium_themes`,
  `revenuecat_tiers_offering_id = 'tiers'`.

Ne supprime aucune colonne, aucune clé, aucun trigger (c'est L15).

### 4. Webhook

Dans `supabase/functions/revenuecat-webhook/` :
- **lis d'abord** la doc RevenueCat des webhooks (types d'événements,
  `entitlement_ids`, `expiration_at_ms`, `PRODUCT_CHANGE`) ;
- extrais la logique dans des fonctions pures (`deriveTier`, `deriveStatus`) ;
- `tier` : `'god'` si `'premium'` ∈ `entitlement_ids`, sinon `'pro'` si `'pro'` ∈
  `entitlement_ids`, sinon repli sur une table `product_id → tier` en dur
  (`com.wakeapp.pro.*` → god, `com.wakeapp.tier.pro.*` → pro) ;
- `CANCELLATION` : `status = 'canceled'` **et** fin de période =
  `expiration_at_ms` → l'accès reste jusqu'à cette date ;
- upgrade Pro → God (immédiat chez Apple) et downgrade God → Pro (effectif au
  renouvellement) : le plan stocké doit suivre ce qu'Apple facture réellement ;
- tests Deno sur `deriveTier` / `deriveStatus` (au moins : achat Pro, achat God,
  upgrade, downgrade, annulation avec période restante, expiration, entitlement
  inconnu).

**Le slug déployé est `super-processor`**, pas le nom du dossier. Vérifie dans
`docs/PAYWALL_TRIAL_RUNBOOK.md` comment il a été déployé avant de proposer la
commande de déploiement.

### 5. Application en prod — uniquement avec l'accord de Timo

Montre à Timo, dans cet ordre, et attends un oui explicite pour chacun :
1. le SQL complet de `20261010_2_access_tiers.sql` ;
2. la commande de déploiement du webhook.

Après application, vérifie et consigne : `_wakeapp_tier` d'un compte fondateur
(override) = `god` ; d'un compte sans abonnement = `free` ; `get_my_access()`
appelé en tant qu'utilisateur renvoie le bon JSON.

## Gates de fin

- [ ] `docs/SERVER_ACCESS_TIERS.md` contient l'état relevé (étape 1) et ce qui a été appliqué.
- [ ] Les deux migrations existent ; `grep -c "_wakeapp_tier\|get_my_access" supabase/migrations/20261010_2_access_tiers.sql` ≥ 2.
- [ ] `deno test supabase/functions/revenuecat-webhook/` vert (si Deno est absent, dis-le et donne la commande).
- [ ] Soit appliqué en prod avec les vérifications consignées, soit noté « en attente de l'accord de Timo ».

## Rapport final

Fichiers touchés, sorties des gates, écarts entre la prod et le contrat, ce qui
est appliqué / pas appliqué.
