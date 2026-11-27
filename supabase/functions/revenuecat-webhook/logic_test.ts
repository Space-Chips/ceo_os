// Tests de logic.ts. Lancer :  deno test supabase/functions/revenuecat-webhook/
//
// Chaque scénario rejoue des événements dans l'ordre, sur une « ligne » en mémoire
// mise à jour comme le fait l'upsert Supabase (onConflict: created_by : seules les
// colonnes fournies sont écrasées). On vérifie ce qui est STOCKÉ ; le calcul de
// l'accès à partir de ces colonnes est testé côté SQL (_wakeapp_tier).

import assert from 'node:assert/strict';
import {
  deriveStatus,
  deriveTier,
  planSubscriptionUpdate,
  type RevenueCatEvent,
  tierFromEntitlements,
  tierFromProductId,
} from './logic.ts';

const USER = '11111111-1111-4111-8111-111111111111';
const NOW = new Date('2026-10-10T12:00:00.000Z');
const DAY = 24 * 3600 * 1000;

const GOD_MONTHLY = 'com.wakeapp.pro.monthly';
const GOD_WEEKLY = 'com.wakeapp.pro.weekly';
const PRO_MONTHLY = 'com.wakeapp.tier.pro.monthly';
const PRO_WEEKLY = 'com.wakeapp.tier.pro.weekly';

// Entitlements tels que RevenueCat les enverra (PLAN §4.4) :
const GOD_ENTS = ['premium', 'pro']; // produits God → les deux entitlements
const PRO_ENTS = ['pro']; // produits Pro → `pro` seulement

type Row = Record<string, unknown>;

let seq = 0;
function ev(type: string, fields: Partial<RevenueCatEvent> = {}): RevenueCatEvent {
  seq += 1;
  return {
    id: `evt-${seq}`,
    type,
    app_user_id: USER,
    original_app_user_id: USER,
    period_type: 'NORMAL',
    store: 'APP_STORE',
    purchased_at_ms: NOW.getTime(),
    expiration_at_ms: NOW.getTime() + 30 * DAY,
    event_timestamp_ms: NOW.getTime() + seq,
    ...fields,
  };
}

/** Applique un événement à une ligne en mémoire ; renvoie la nouvelle ligne et la décision. */
function apply(row: Row | null, event: RevenueCatEvent) {
  const update = planSubscriptionUpdate(event, row as { tier?: string | null } | null, {
    appUserId: USER,
    eventId: event.id as string,
    eventAt: new Date(event.event_timestamp_ms ?? NOW.getTime()),
    now: NOW,
    payload: { event: { id: event.id ?? null, type: event.type ?? null } },
  });
  if (update.action === 'ignore') return { row, update };
  return { row: { ...(row ?? {}), ...update.row }, update };
}

function replay(events: RevenueCatEvent[], start: Row | null = null): Row | null {
  let row = start;
  for (const event of events) row = apply(row, event).row;
  return row;
}

// ───────────────────────────── deriveTier ─────────────────────────────

Deno.test('deriveTier : premium → god, pro seul → pro', () => {
  assert.equal(deriveTier(ev('RENEWAL', { entitlement_ids: ['premium'] })), 'god');
  assert.equal(deriveTier(ev('RENEWAL', { entitlement_ids: GOD_ENTS })), 'god');
  assert.equal(deriveTier(ev('RENEWAL', { entitlement_ids: PRO_ENTS })), 'pro');
});

Deno.test('deriveTier : le god l\'emporte quel que soit l\'ordre des entitlements', () => {
  assert.equal(tierFromEntitlements(['pro', 'premium']), 'god');
  assert.equal(tierFromEntitlements(['premium', 'pro']), 'god');
});

Deno.test('deriveTier : entitlements absents ou nuls → repli sur le product_id', () => {
  assert.equal(deriveTier(ev('RENEWAL', { product_id: GOD_WEEKLY })), 'god');
  assert.equal(deriveTier(ev('RENEWAL', { product_id: PRO_WEEKLY, entitlement_ids: null })), 'pro');
  assert.equal(deriveTier(ev('RENEWAL', { product_id: PRO_MONTHLY, entitlement_ids: [] })), 'pro');
});

Deno.test('deriveTier : entitlement inconnu → repli produit, sinon null', () => {
  assert.equal(
    deriveTier(ev('RENEWAL', { entitlement_ids: ['mystery'], product_id: PRO_WEEKLY })),
    'pro',
  );
  assert.equal(
    deriveTier(ev('RENEWAL', { entitlement_ids: ['mystery'], product_id: 'com.other.app.monthly' })),
    null,
  );
  assert.equal(deriveTier(ev('RENEWAL', {})), null);
});

Deno.test('tierFromProductId : les deux familles de produits ne se confondent pas', () => {
  assert.equal(tierFromProductId(GOD_MONTHLY), 'god');
  assert.equal(tierFromProductId(GOD_WEEKLY), 'god');
  assert.equal(tierFromProductId(PRO_MONTHLY), 'pro');
  assert.equal(tierFromProductId(PRO_WEEKLY), 'pro');
  assert.equal(tierFromProductId('com.wakeapp.pro'), null);
  assert.equal(tierFromProductId(''), null);
  assert.equal(tierFromProductId(undefined), null);
});

// ───────────────────────────── deriveStatus ─────────────────────────────

Deno.test('deriveStatus : cycle de vie', () => {
  const s = (type: string, f: Partial<RevenueCatEvent> = {}) => deriveStatus(ev(type, f));
  assert.equal(s('INITIAL_PURCHASE'), 'active');
  assert.equal(s('RENEWAL'), 'active');
  assert.equal(s('UNCANCELLATION'), 'active');
  assert.equal(s('NON_RENEWING_PURCHASE'), 'active');
  assert.equal(s('SUBSCRIPTION_EXTENDED'), 'active');
  assert.equal(s('REFUND_REVERSED'), 'active');
  assert.equal(s('BILLING_ISSUE'), 'past_due');
  assert.equal(s('CANCELLATION'), 'canceled');
  assert.equal(s('SUBSCRIPTION_PAUSED'), 'canceled');
  assert.equal(s('EXPIRATION'), 'inactive');
});

Deno.test('deriveStatus : essai (period_type en MAJUSCULES chez RevenueCat) → trialing', () => {
  assert.equal(deriveStatus(ev('INITIAL_PURCHASE', { period_type: 'TRIAL' })), 'trialing');
  assert.equal(deriveStatus(ev('INITIAL_PURCHASE', { period_type: 'trial' })), 'trialing');
  assert.equal(deriveStatus(ev('RENEWAL', { period_type: 'INTRO' })), 'active');
  assert.equal(deriveStatus(ev('RENEWAL', { period_type: 'PROMOTIONAL' })), 'active');
});

Deno.test('deriveStatus : casse du type indifférente', () => {
  assert.equal(deriveStatus(ev('cancellation')), 'canceled');
});

Deno.test('deriveStatus : types hors cycle de vie ou inconnus → null (on ne touche pas l\'abonnement)', () => {
  for (const type of [
    'TEST',
    'TRANSFER',
    'EXPERIMENT_ENROLLMENT',
    'INVOICE_ISSUANCE',
    'TEMPORARY_ENTITLEMENT_GRANT',
    'VIRTUAL_CURRENCY_TRANSACTION',
    'SUBSCRIBER_ALIAS',
    'PRICE_INCREASE_CONSENT_REQUIRED',
    'PRODUCT_CHANGE',
    'UN_TYPE_DU_FUTUR',
    '',
  ]) {
    assert.equal(deriveStatus(ev(type)), null, type);
  }
  assert.equal(deriveStatus({ id: 'x' }), null);
});

// ───────────────────────────── scénarios ─────────────────────────────

Deno.test('achat Pro : plan pro, actif, produit et période enregistrés', () => {
  const row = replay([
    ev('INITIAL_PURCHASE', {
      product_id: PRO_MONTHLY,
      entitlement_ids: PRO_ENTS,
      purchased_at_ms: NOW.getTime(),
      expiration_at_ms: NOW.getTime() + 30 * DAY,
    }),
  ]);
  assert.equal(row?.tier, 'pro');
  assert.equal(row?.status, 'active');
  assert.equal(row?.product_id, PRO_MONTHLY);
  assert.equal(row?.period_ends_at, new Date(NOW.getTime() + 30 * DAY).toISOString());
  assert.equal(row?.trial_ends_at, null);
  assert.equal(row?.last_error, null);
});

Deno.test('achat God : plan god', () => {
  const row = replay([
    ev('INITIAL_PURCHASE', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }),
  ]);
  assert.equal(row?.tier, 'god');
  assert.equal(row?.status, 'active');
});

Deno.test('achat God historique (entitlement premium seul, comme en prod au 10/10/2026)', () => {
  const row = replay([
    ev('INITIAL_PURCHASE', { product_id: GOD_MONTHLY, entitlement_ids: ['premium'] }),
  ]);
  assert.equal(row?.tier, 'god');
});

Deno.test('essai God de 14 jours : trialing et trial_ends_at = fin de l\'essai', () => {
  const end = NOW.getTime() + 14 * DAY;
  const row = replay([
    ev('INITIAL_PURCHASE', {
      product_id: GOD_MONTHLY,
      entitlement_ids: GOD_ENTS,
      period_type: 'TRIAL',
      expiration_at_ms: end,
    }),
  ]);
  assert.equal(row?.status, 'trialing');
  assert.equal(row?.tier, 'god');
  assert.equal(row?.trial_ends_at, new Date(end).toISOString());
  assert.equal(row?.period_ends_at, new Date(end).toISOString());
});

Deno.test('upgrade Pro → God : le plan monte tout de suite, sans toucher à la période', () => {
  const periodEnd = NOW.getTime() + 20 * DAY;
  let row = replay([
    ev('INITIAL_PURCHASE', {
      product_id: PRO_MONTHLY,
      entitlement_ids: PRO_ENTS,
      expiration_at_ms: periodEnd,
    }),
  ]);
  assert.equal(row?.tier, 'pro');

  // PRODUCT_CHANGE : product_id = ancien produit, new_product_id = cible (doc RevenueCat).
  const change = apply(
    row,
    ev('PRODUCT_CHANGE', {
      product_id: PRO_MONTHLY,
      new_product_id: GOD_MONTHLY,
      entitlement_ids: PRO_ENTS,
      expiration_at_ms: periodEnd,
    }),
  );
  assert.equal(change.update.action, 'upsert');
  row = change.row;
  assert.equal(row?.tier, 'god');
  // l'ancienne période / l'ancien produit / le statut sont inchangés
  assert.equal(row?.product_id, PRO_MONTHLY);
  assert.equal(row?.period_ends_at, new Date(periodEnd).toISOString());
  assert.equal(row?.status, 'active');

  // Le RENEWAL qui suit (le changement prend effet) pose le nouveau produit et la nouvelle période.
  const newEnd = NOW.getTime() + 30 * DAY;
  row = apply(
    row,
    ev('RENEWAL', {
      product_id: GOD_MONTHLY,
      entitlement_ids: GOD_ENTS,
      expiration_at_ms: newEnd,
    }),
  ).row;
  assert.equal(row?.tier, 'god');
  assert.equal(row?.product_id, GOD_MONTHLY);
  assert.equal(row?.period_ends_at, new Date(newEnd).toISOString());
});

Deno.test('upgrade : si le RENEWAL arrive sans PRODUCT_CHANGE, le plan monte quand même', () => {
  const row = replay([
    ev('INITIAL_PURCHASE', { product_id: PRO_WEEKLY, entitlement_ids: PRO_ENTS }),
    ev('RENEWAL', { product_id: GOD_WEEKLY, entitlement_ids: GOD_ENTS }),
  ]);
  assert.equal(row?.tier, 'god');
  assert.equal(row?.product_id, GOD_WEEKLY);
});

Deno.test('downgrade God → Pro : le God est conservé jusqu\'au renouvellement', () => {
  const periodEnd = NOW.getTime() + 10 * DAY;
  let row = replay([
    ev('INITIAL_PURCHASE', {
      product_id: GOD_MONTHLY,
      entitlement_ids: GOD_ENTS,
      expiration_at_ms: periodEnd,
    }),
  ]);

  // La demande de descente part maintenant : Apple l'appliquera au renouvellement.
  const change = apply(
    row,
    ev('PRODUCT_CHANGE', {
      product_id: GOD_MONTHLY,
      new_product_id: PRO_MONTHLY,
      entitlement_ids: GOD_ENTS,
      expiration_at_ms: periodEnd,
    }),
  );
  assert.equal(change.update.action, 'ignore');
  row = change.row;
  assert.equal(row?.tier, 'god');
  assert.equal(row?.product_id, GOD_MONTHLY);

  // Au renouvellement, c'est le produit Pro qui est facturé : le plan descend.
  const newEnd = periodEnd + 30 * DAY;
  row = apply(
    row,
    ev('RENEWAL', {
      product_id: PRO_MONTHLY,
      entitlement_ids: PRO_ENTS,
      expiration_at_ms: newEnd,
    }),
  ).row;
  assert.equal(row?.tier, 'pro');
  assert.equal(row?.product_id, PRO_MONTHLY);
  assert.equal(row?.status, 'active');
});

Deno.test('downgrade : même si RevenueCat n\'envoyait que les entitlements du nouveau produit, le plan ne descend pas avant le renouvellement', () => {
  const row = replay([
    ev('INITIAL_PURCHASE', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }),
    ev('PRODUCT_CHANGE', {
      product_id: GOD_MONTHLY,
      new_product_id: PRO_MONTHLY,
      entitlement_ids: PRO_ENTS,
    }),
  ]);
  assert.equal(row?.tier, 'god');
});

Deno.test('changement de durée au sein du même plan (God hebdo → God mensuel) : ignoré jusqu\'au RENEWAL', () => {
  const start = replay([
    ev('INITIAL_PURCHASE', { product_id: GOD_WEEKLY, entitlement_ids: GOD_ENTS }),
  ]);
  const change = apply(
    start,
    ev('PRODUCT_CHANGE', {
      product_id: GOD_WEEKLY,
      new_product_id: GOD_MONTHLY,
      entitlement_ids: GOD_ENTS,
    }),
  );
  assert.equal(change.update.action, 'ignore');
  assert.deepEqual(change.row, start);
});

Deno.test('PRODUCT_CHANGE sans ligne existante ou vers un produit inconnu : ignoré', () => {
  assert.equal(
    apply(null, ev('PRODUCT_CHANGE', { product_id: PRO_MONTHLY, new_product_id: GOD_MONTHLY }))
      .update.action,
    'ignore',
  );
  const start = replay([
    ev('INITIAL_PURCHASE', { product_id: PRO_MONTHLY, entitlement_ids: PRO_ENTS }),
  ]);
  assert.equal(
    apply(start, ev('PRODUCT_CHANGE', { product_id: PRO_MONTHLY, new_product_id: 'com.other.x' }))
      .update.action,
    'ignore',
  );
});

Deno.test('annulation avec période restante : statut canceled, plan conservé, fin de période = expiration_at_ms', () => {
  const periodEnd = NOW.getTime() + 12 * DAY;
  const canceledAt = NOW.getTime() - 1000;
  const row = replay([
    ev('INITIAL_PURCHASE', {
      product_id: GOD_MONTHLY,
      entitlement_ids: GOD_ENTS,
      expiration_at_ms: periodEnd,
    }),
    ev('CANCELLATION', {
      product_id: GOD_MONTHLY,
      entitlement_ids: GOD_ENTS,
      expiration_at_ms: periodEnd,
      canceled_at_ms: canceledAt,
      cancel_reason: 'UNSUBSCRIBE',
    }),
  ]);
  assert.equal(row?.status, 'canceled');
  assert.equal(row?.tier, 'god');
  assert.equal(row?.period_ends_at, new Date(periodEnd).toISOString());
  assert.equal(row?.canceled_at, new Date(canceledAt).toISOString());
});

Deno.test('annulation sans canceled_at_ms : la date de l\'événement sert de date d\'annulation', () => {
  const evt = ev('CANCELLATION', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS });
  const row = apply(null, evt).row;
  assert.equal(row?.canceled_at, new Date(evt.event_timestamp_ms as number).toISOString());
});

Deno.test('annulation pendant l\'essai : l\'essai va à son terme (canceled + fin d\'essai)', () => {
  const end = NOW.getTime() + 9 * DAY;
  const row = replay([
    ev('INITIAL_PURCHASE', {
      product_id: GOD_MONTHLY,
      entitlement_ids: GOD_ENTS,
      period_type: 'TRIAL',
      expiration_at_ms: end,
    }),
    ev('CANCELLATION', {
      product_id: GOD_MONTHLY,
      entitlement_ids: GOD_ENTS,
      period_type: 'TRIAL',
      expiration_at_ms: end,
    }),
  ]);
  assert.equal(row?.status, 'canceled');
  assert.equal(row?.period_ends_at, new Date(end).toISOString());
  assert.equal(row?.trial_ends_at, new Date(end).toISOString());
});

Deno.test('réactivation (UNCANCELLATION) : retour à active, date d\'annulation effacée', () => {
  const row = replay([
    ev('INITIAL_PURCHASE', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }),
    ev('CANCELLATION', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }),
    ev('UNCANCELLATION', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }),
  ]);
  assert.equal(row?.status, 'active');
  assert.equal(row?.canceled_at, null);
  assert.equal(row?.tier, 'god');
});

Deno.test('expiration : statut inactive, le plan de l\'événement reste consigné', () => {
  const end = NOW.getTime() - 1000;
  const row = replay([
    ev('INITIAL_PURCHASE', { product_id: PRO_MONTHLY, entitlement_ids: PRO_ENTS }),
    ev('CANCELLATION', { product_id: PRO_MONTHLY, entitlement_ids: PRO_ENTS }),
    ev('EXPIRATION', {
      product_id: PRO_MONTHLY,
      entitlement_ids: PRO_ENTS,
      expiration_at_ms: end,
    }),
  ]);
  assert.equal(row?.status, 'inactive');
  assert.equal(row?.tier, 'pro');
  assert.equal(row?.period_ends_at, new Date(end).toISOString());
});

Deno.test('problème de paiement : past_due', () => {
  const row = replay([
    ev('INITIAL_PURCHASE', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }),
    ev('BILLING_ISSUE', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }),
  ]);
  assert.equal(row?.status, 'past_due');
  assert.equal(row?.tier, 'god');
});

Deno.test('entitlement inconnu et produit inconnu : le plan stocké est conservé et l\'erreur consignée', () => {
  const start = replay([
    ev('INITIAL_PURCHASE', { product_id: PRO_MONTHLY, entitlement_ids: PRO_ENTS }),
  ]);
  const { row, update } = apply(
    start,
    ev('RENEWAL', { product_id: 'com.other.thing', entitlement_ids: ['mystery'] }),
  );
  assert.equal(update.action, 'upsert');
  assert.equal(row?.tier, 'pro', 'le plan précédent n\'est pas écrasé');
  assert.equal(row?.status, 'active');
  assert.match(String(row?.last_error), /Unknown plan.*com\.other\.thing.*mystery/);
  assert.equal(typeof row?.last_error_at, 'string');
});

Deno.test('entitlement inconnu mais produit connu : le plan vient du produit', () => {
  const row = replay([
    ev('INITIAL_PURCHASE', { product_id: PRO_WEEKLY, entitlement_ids: ['mystery'] }),
  ]);
  assert.equal(row?.tier, 'pro');
  assert.equal(row?.last_error, null);
});

Deno.test('événement inconnu sur un abonné : rien n\'est écrit', () => {
  const start = replay([
    ev('INITIAL_PURCHASE', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }),
  ]);
  for (const type of ['TEST', 'TRANSFER', 'EXPERIMENT_ENROLLMENT', 'INVOICE_ISSUANCE', 'FUTUR']) {
    const out = apply(start, ev(type, { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS }));
    assert.equal(out.update.action, 'ignore', type);
    assert.deepEqual(out.row, start, type);
  }
});

Deno.test('chaque écriture porte les marqueurs d\'ordre et d\'idempotence', () => {
  const evt = ev('RENEWAL', { product_id: GOD_MONTHLY, entitlement_ids: GOD_ENTS });
  const row = apply(null, evt).row;
  assert.equal(row?.last_webhook_event_id, evt.id);
  assert.equal(row?.last_webhook_event_at, new Date(evt.event_timestamp_ms as number).toISOString());
  assert.equal(row?.created_by, USER);
  assert.equal(row?.provider, 'revenuecat');
});

Deno.test('un événement sans type ne touche pas l\'abonnement', () => {
  const out = apply(null, { id: 'e1', app_user_id: USER, product_id: GOD_MONTHLY });
  assert.equal(out.update.action, 'ignore');
});
