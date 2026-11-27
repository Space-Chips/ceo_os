// Logique pure du webhook RevenueCat : aucun import, aucun accès réseau, aucune
// variable d'environnement. index.ts fait les entrées/sorties ; ici on décide.
// Les tests (logic_test.ts) rejouent des suites d'événements sur ces fonctions.
//
// Contrat des plans : _HUB/refonte_3_plans/PLAN.md §4.1 et §4.4.
//   • entitlement `premium` = God (les produits God sont aussi rattachés à `pro`)
//   • entitlement `pro`     = Pro
//   • repli sur le product_id quand les entitlements ne tranchent pas

export type Json =
  | string
  | number
  | boolean
  | null
  | { [key: string]: Json }
  | Json[];

export type Tier = 'pro' | 'god';
export type SubscriptionStatus =
  | 'active'
  | 'trialing'
  | 'past_due'
  | 'canceled'
  | 'inactive';

export type RevenueCatEvent = {
  id?: string;
  type?: string;
  app_user_id?: string;
  original_app_user_id?: string;
  product_id?: string;
  new_product_id?: string;
  entitlement_ids?: string[] | null;
  store?: string;
  purchased_at_ms?: number;
  expiration_at_ms?: number | null;
  canceled_at_ms?: number | null;
  event_timestamp_ms?: number;
  period_type?: string;
  aliases?: string[];
  [key: string]: Json | undefined;
};

export const GOD_ENTITLEMENT = 'premium';
export const PRO_ENTITLEMENT = 'pro';

// Table de correspondance en dur product_id → plan (repli). Les produits God sont
// les produits historiques `com.wakeapp.pro.*` (leur id ne se renomme pas, seul
// leur nom affiché change) ; les produits Pro sont `com.wakeapp.tier.pro.*`.
const PRODUCT_PREFIX_TIER: ReadonlyArray<readonly [string, Tier]> = [
  ['com.wakeapp.tier.pro.', 'pro'],
  ['com.wakeapp.pro.', 'god'],
];

const TIER_RANK: Record<Tier, number> = { pro: 1, god: 2 };

export function tierRank(tier: Tier | null | undefined): number {
  return tier == null ? 0 : TIER_RANK[tier];
}

export function normalizeText(value: unknown): string | null {
  if (typeof value !== 'string') return null;
  const normalized = value.trim();
  return normalized.length === 0 ? null : normalized;
}

export function toIsoString(
  timestampMs: number | null | undefined,
): string | null {
  if (timestampMs == null) return null;
  if (!Number.isFinite(timestampMs)) return null;
  return new Date(timestampMs).toISOString();
}

function eventType(event: RevenueCatEvent): string {
  return (normalizeText(event.type) ?? '').toUpperCase();
}

/** `premium` ∈ entitlements → god ; sinon `pro` → pro ; sinon null. */
export function tierFromEntitlements(ids: unknown): Tier | null {
  if (!Array.isArray(ids)) return null;
  const set = new Set(ids.map((id) => String(id).trim().toLowerCase()));
  if (set.has(GOD_ENTITLEMENT)) return 'god';
  if (set.has(PRO_ENTITLEMENT)) return 'pro';
  return null;
}

export function tierFromProductId(productId: unknown): Tier | null {
  const id = normalizeText(productId);
  if (!id) return null;
  for (const [prefix, tier] of PRODUCT_PREFIX_TIER) {
    if (id.startsWith(prefix)) return tier;
  }
  return null;
}

/**
 * Plan donné par l'événement : les entitlements d'abord, le product_id en repli.
 * null = inconnu (on n'invente pas de plan : l'appelant le consigne).
 *
 * Pour PRODUCT_CHANGE, `product_id` est l'ANCIEN produit : ne pas utiliser cette
 * fonction pour décider d'un changement de plan, voir planSubscriptionUpdate.
 */
export function deriveTier(event: RevenueCatEvent): Tier | null {
  return (
    tierFromEntitlements(event.entitlement_ids) ??
    tierFromProductId(event.product_id)
  );
}

export function isTrial(event: RevenueCatEvent): boolean {
  // RevenueCat envoie TRIAL | INTRO | NORMAL | PROMOTIONAL | PREPAID en majuscules.
  return (normalizeText(event.period_type) ?? '').toUpperCase() === 'TRIAL';
}

/**
 * Statut d'abonnement que l'événement impose, ou null quand l'événement ne doit
 * PAS toucher à l'abonnement (informatif, hors cycle de vie, type inconnu).
 *
 * Une annulation ne coupe pas l'accès : le statut devient `canceled` et
 * period_ends_at reçoit expiration_at_ms ; c'est la base (`_wakeapp_tier`) qui
 * garde l'accès tant que la période n'est pas échue. L'accès se perd à
 * l'EXPIRATION.
 */
export function deriveStatus(
  event: RevenueCatEvent,
): SubscriptionStatus | null {
  switch (eventType(event)) {
    case 'INITIAL_PURCHASE':
    case 'RENEWAL':
    case 'NON_RENEWING_PURCHASE':
    case 'UNCANCELLATION':
    case 'SUBSCRIPTION_EXTENDED':
    case 'REFUND_REVERSED':
      return isTrial(event) ? 'trialing' : 'active';
    case 'BILLING_ISSUE':
      return 'past_due';
    case 'CANCELLATION':
    // Pause Google Play : « ne pas révoquer l'accès sur cet événement » (doc
    // RevenueCat). Même traitement qu'une annulation : accès jusqu'à la fin de
    // période, puis EXPIRATION.
    case 'SUBSCRIPTION_PAUSED':
      return 'canceled';
    case 'EXPIRATION':
      return 'inactive';
    default:
      // PRODUCT_CHANGE (traité à part), TEST, TRANSFER, EXPERIMENT_ENROLLMENT,
      // INVOICE_ISSUANCE, TEMPORARY_ENTITLEMENT_GRANT, types futurs… : jamais
      // d'accès accordé ou retiré sur un type que l'on ne connaît pas.
      return null;
  }
}

export type UpdateContext = {
  appUserId: string;
  eventId: string;
  eventAt: Date;
  now: Date;
  payload: Json;
};

export type SubscriptionUpdate =
  | { action: 'ignore'; reason: string }
  | { action: 'upsert'; row: Record<string, unknown> };

/**
 * Décide quoi écrire dans billing_subscriptions pour un événement.
 *
 * `existing` : la ligne actuelle (ou null). Seul son `tier` sert, uniquement pour
 * PRODUCT_CHANGE.
 *
 * PRODUCT_CHANGE (App Store) part quand le changement est DEMANDÉ ; product_id est
 * l'ancien produit et expiration_at_ms l'ancienne période (doc RevenueCat).
 *   • montée de plan (Pro → God) : Apple l'applique tout de suite, le plan monte
 *     immédiatement ; période et produit attendent le RENEWAL qui suit.
 *   • descente (God → Pro) ou même plan (mensuel ↔ hebdo) : Apple applique au
 *     renouvellement → on ne touche à rien, le RENEWAL porte le nouveau produit.
 */
export function planSubscriptionUpdate(
  event: RevenueCatEvent,
  existing: { tier?: string | null } | null,
  ctx: UpdateContext,
): SubscriptionUpdate {
  const type = eventType(event);
  // Marqueurs d'ordre / d'idempotence lus par index.ts à la livraison suivante.
  const markers = () => ({
    last_webhook_event_id: ctx.eventId,
    last_webhook_event_at: ctx.eventAt.toISOString(),
    last_synced_at: ctx.now.toISOString(),
  });

  if (type === 'PRODUCT_CHANGE') {
    if (!existing) return { action: 'ignore', reason: 'product_change_no_row' };
    const target = tierFromProductId(event.new_product_id);
    const current = existing.tier === 'pro' || existing.tier === 'god'
      ? existing.tier
      : null;
    if (target === null || tierRank(target) <= tierRank(current)) {
      return { action: 'ignore', reason: 'product_change_not_an_upgrade' };
    }
    return {
      action: 'upsert',
      row: {
        created_by: ctx.appUserId,
        tier: target,
        ...markers(),
        last_error: null,
        last_error_at: null,
      },
    };
  }

  const status = deriveStatus(event);
  if (status === null) {
    return { action: 'ignore', reason: `event_type_ignored:${type || 'none'}` };
  }

  const tier = deriveTier(event);
  const periodEndsAt = toIsoString(event.expiration_at_ms);
  const canceledAt = type === 'CANCELLATION'
    ? toIsoString(event.canceled_at_ms ?? event.event_timestamp_ms)
    : toIsoString(event.canceled_at_ms);

  // Plan inconnu : on n'écrit pas `tier` (la valeur déjà stockée est conservée) et
  // on le consigne dans last_error pour qu'un humain le voie.
  const tierProblem = tier === null
    ? `Unknown plan: product_id=${normalizeText(event.product_id) ?? 'null'} ` +
      `entitlement_ids=${JSON.stringify(event.entitlement_ids ?? null)}`
    : null;

  return {
    action: 'upsert',
    row: {
      created_by: ctx.appUserId,
      status,
      provider: 'revenuecat',
      external_customer_id:
        normalizeText(event.original_app_user_id) ?? ctx.appUserId,
      external_subscription_id:
        normalizeText(event.id) ?? normalizeText(event.product_id),
      product_id: normalizeText(event.product_id),
      price_id: normalizeText(event.product_id),
      ...(tier ? { tier } : {}),
      trial_ends_at: isTrial(event) ? periodEndsAt : null,
      period_starts_at: toIsoString(event.purchased_at_ms),
      period_ends_at: periodEndsAt,
      canceled_at: canceledAt,
      provider_payload: ctx.payload,
      ...markers(),
      last_error: tierProblem,
      last_error_at: tierProblem ? ctx.now.toISOString() : null,
    },
  };
}
