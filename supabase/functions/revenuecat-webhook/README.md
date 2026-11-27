# RevenueCat Webhook — plans, observabilité, rejeu

Déployé sous le slug **`super-processor`** (le dossier s'appelle `revenuecat-webhook`).
Commande de déploiement, ordre avec la migration SQL et état de la prod :
[`docs/SERVER_ACCESS_TIERS.md`](../../../docs/SERVER_ACCESS_TIERS.md).

## Fichiers

- `index.ts` — entrées/sorties : authentification, journal des événements, garde d'ordre
  et d'idempotence, écriture de `billing_subscriptions`.
- `logic.ts` — décisions pures : `deriveTier`, `deriveStatus`, `planSubscriptionUpdate`.
- `logic_test.ts` — tests (`deno test supabase/functions/revenuecat-webhook/`).

## Ce qui est enregistré

- Chaque livraison est journalisée dans `billing_webhook_events` (upsert sur `provider,event_id`),
  y compris celles qui ne modifient pas l'abonnement.
- L'abonnement courant est dans `billing_subscriptions` (upsert sur `created_by`) :
  `status`, `tier` (`pro` | `god`), `product_id`, `period_starts_at`, `period_ends_at`,
  `trial_ends_at`, `canceled_at`, plus `last_webhook_event_id/at` (ordre, idempotence) et
  `last_error/_at` (effacés à la prochaine écriture réussie).
- Le plan effectif d'un utilisateur n'est **pas** lu ici : c'est la base qui le calcule
  (`_wakeapp_tier`, `get_my_access()`), à partir de ces colonnes et des overrides.

## Plan (`tier`)

`premium` ∈ `entitlement_ids` → `god` ; sinon `pro` ∈ `entitlement_ids` → `pro` ; sinon repli sur le
`product_id` (`com.wakeapp.pro.*` → god, `com.wakeapp.tier.pro.*` → pro). Plan inconnu : `tier` n'est pas
écrasé et `last_error` le consigne.

## Cycle de vie

| événement | `status` | accès |
|---|---|---|
| achat / renouvellement / réactivation | `active` (`trialing` si `period_type = TRIAL`) | oui |
| `CANCELLATION`, `SUBSCRIPTION_PAUSED` | `canceled`, `period_ends_at = expiration_at_ms` | **oui jusqu'à `period_ends_at`** |
| `EXPIRATION` | `inactive` | non |
| `BILLING_ISSUE` | `past_due` | non |
| `PRODUCT_CHANGE` | inchangé ; le plan **monte** tout de suite (Pro → God), il ne descend jamais ici | inchangé |
| autre (`TEST`, `TRANSFER`…) | aucune écriture | inchangé |

`PRODUCT_CHANGE` part quand le changement est demandé : le `RENEWAL` suivant porte le nouveau produit
quand Apple l'applique (immédiat pour une montée, au renouvellement pour une descente).

## Quand le premium semble « verrouillé » après un achat

Causes habituelles :
- délai ou panne de livraison RevenueCat (jusqu'à 5 essais, 5 → 80 min) ;
- mauvais `app_user_id` (doit être l'UUID Supabase — sinon 400/404) ;
- variables d'environnement de la fonction (`REVENUECAT_WEBHOOK_AUTH`, `SERVICE_ROLE_KEY`).

Regarder `billing_subscriptions.last_error` / `last_error_at` pour l'utilisateur concerné.
Le client garde une courte fenêtre de grâce basée sur les entitlements RevenueCat, donc l'achat se
débloque tout de suite même si le miroir serveur est en retard.

## Rejeu (manuel)

1. Retrouver le payload de l'événement dans `billing_webhook_events`.
2. Le renvoyer à l'endpoint avec l'en-tête `Authorization` attendu.
3. `event_id` est stable et l'écriture est un upsert : un rejeu est idempotent (même `id` → `deduped`,
   plus ancien que l'état actuel → `stale`).
