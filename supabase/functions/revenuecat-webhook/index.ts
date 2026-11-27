import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import {
  type Json,
  normalizeText,
  planSubscriptionUpdate,
  type RevenueCatEvent,
} from './logic.ts';

// Slug déployé : `super-processor` (le dossier s'appelle revenuecat-webhook).
// Déploiement et ordre : docs/SERVER_ACCESS_TIERS.md.
//
// Ce que la fonction tient à jour : billing_subscriptions (statut, période, plan
// `tier`). Le plan effectif d'un utilisateur est calculé par la base
// (_wakeapp_tier / get_my_access) ; la décision événement → colonnes est dans
// logic.ts.

const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
// SERVICE_ROLE_KEY est le secret déjà utilisé par la version déployée ;
// SUPABASE_SERVICE_ROLE_KEY est celui que Supabase injecte lui-même.
const serviceRoleKey = Deno.env.get('SERVICE_ROLE_KEY') ||
  Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') || '';
const revenueCatAuth = Deno.env.get('REVENUECAT_WEBHOOK_AUTH') ?? '';

if (!supabaseUrl || !serviceRoleKey) {
  throw new Error('Supabase service role environment is missing.');
}

// Fail loud at boot if the shared secret is missing — this webhook MUST be
// authenticated. RevenueCat sends this header per dashboard configuration.
if (!revenueCatAuth) {
  throw new Error('REVENUECAT_WEBHOOK_AUTH is not configured.');
}

const supabase = createClient(supabaseUrl, serviceRoleKey, {
  auth: { persistSession: false },
});

const UUID_PATTERN = /^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$/i;

Deno.serve(async (request) => {
  if (request.method !== 'POST') {
    return new Response('Method not allowed', { status: 405 });
  }

  const header = request.headers.get('authorization') ?? '';
  const expected = `Bearer ${revenueCatAuth}`;
  if (header !== expected) {
    return new Response('Unauthorized', { status: 401 });
  }

  let payload: Record<string, Json>;
  try {
    payload = await request.json();
  } catch (_) {
    return new Response('Invalid JSON', { status: 400 });
  }

  const event = ((payload['event'] as Record<string, Json> | undefined) ??
    payload) as unknown as RevenueCatEvent;
  const appUserId =
    normalizeText(event.app_user_id) ??
    normalizeText(event.original_app_user_id);
  if (!appUserId) {
    return new Response('Missing app_user_id', { status: 400 });
  }
  if (!UUID_PATTERN.test(appUserId)) {
    return new Response('Invalid app_user_id', { status: 400 });
  }

  // Confirm the user exists in auth.users before treating app_user_id as a
  // billable identity. Prevents a leaked bearer from granting premium to
  // arbitrary UUIDs that don't match a real account.
  const { data: userLookup, error: userLookupError } =
    await supabase.auth.admin.getUserById(appUserId);
  if (userLookupError || !userLookup?.user) {
    return new Response('Unknown app_user_id', { status: 404 });
  }

  // Require a stable provider event id for idempotency. Without it we cannot
  // safely dedupe replays and out-of-order deliveries.
  const eventId = normalizeText(event.id);
  if (!eventId) {
    return new Response('Missing event.id', { status: 400 });
  }

  const providerPayload = payload as Json;

  const { error: eventError } = await supabase.from('billing_webhook_events').upsert(
    {
      provider: 'revenuecat',
      event_id: eventId,
      event_type: normalizeText(event.type),
      created_by: appUserId,
      payload: providerPayload,
    },
    { onConflict: 'provider,event_id' },
  );

  if (eventError) {
    await recordError(
      appUserId,
      `Failed to persist webhook event: ${eventError.message}`,
    );
    return new Response(`Failed to persist webhook event: ${eventError.message}`, {
      status: 500,
    });
  }

  // Ordering guard: ignore deliveries that are older than what we already
  // persisted for this customer. RevenueCat can retry / reorder events.
  const incomingTimestampMs = Number.isFinite(event.event_timestamp_ms ?? NaN)
    ? (event.event_timestamp_ms as number)
    : Date.now();
  const incomingTimestamp = new Date(incomingTimestampMs);

  const { data: existingSubscription, error: existingError } = await supabase
    .from('billing_subscriptions')
    .select('last_webhook_event_at, last_webhook_event_id, tier')
    .eq('created_by', appUserId)
    .maybeSingle();

  if (existingError) {
    // Ne pas décider à l'aveugle : 5xx → RevenueCat rejoue la livraison.
    await recordError(
      appUserId,
      `Failed to read billing subscription: ${existingError.message}`,
    );
    return new Response(
      `Failed to read billing subscription: ${existingError.message}`,
      { status: 500 },
    );
  }

  if (
    existingSubscription?.last_webhook_event_id === eventId
  ) {
    // Exact replay of the same event — already mirrored.
    return Response.json({ ok: true, deduped: true });
  }
  if (
    existingSubscription?.last_webhook_event_at &&
    new Date(existingSubscription.last_webhook_event_at).getTime() >
      incomingTimestamp.getTime()
  ) {
    // Stale (out-of-order) event — keep the webhook event log row but skip
    // overwriting the subscription state.
    return Response.json({ ok: true, skipped: 'stale' });
  }

  const update = planSubscriptionUpdate(event, existingSubscription, {
    appUserId,
    eventId,
    eventAt: incomingTimestamp,
    now: new Date(),
    payload: providerPayload,
  });

  if (update.action === 'ignore') {
    // L'événement reste dans billing_webhook_events ; l'abonnement n'est pas touché.
    return Response.json({ ok: true, ignored: update.reason });
  }

  const { error: subscriptionError } = await supabase.from(
    'billing_subscriptions',
  ).upsert(update.row, { onConflict: 'created_by' });

  if (subscriptionError) {
    await recordError(
      appUserId,
      `Failed to upsert billing subscription: ${subscriptionError.message}`,
    );
    return new Response(
      `Failed to upsert billing subscription: ${subscriptionError.message}`,
      { status: 500 },
    );
  }

  return Response.json({ ok: true });
});

// Consigne une erreur SANS toucher au statut ni au marqueur d'ordre : un échec
// passager ne doit ni retirer l'accès d'un abonné ni faire classer « périmée »
// la nouvelle livraison de RevenueCat.
async function recordError(appUserId: string, message: string): Promise<void> {
  await supabase.from('billing_subscriptions').upsert(
    {
      created_by: appUserId,
      provider: 'revenuecat',
      last_error: message,
      last_error_at: new Date().toISOString(),
      last_synced_at: new Date().toISOString(),
    },
    { onConflict: 'created_by' },
  );
}
