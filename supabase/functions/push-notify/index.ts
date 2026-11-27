// Sends an APNs push to every device belonging to a user.
//
// Talks to Apple directly rather than through Firebase: one less vendor between
// the server and the phone, one less SDK in the app, and no second copy of the
// device registry to keep in sync. The cost is that the provider token has to
// be signed here, which is what most of this file is.
//
// Secrets (Supabase dashboard → Edge Functions → Secrets):
//   APNS_KEY       the contents of the .p8 auth key, newlines and all
//   APNS_KEY_ID    the key's 10-character id
//   APNS_TEAM_ID   the Apple Developer team id
//   APNS_TOPIC     the app's bundle id
import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

const supabaseUrl = Deno.env.get('SUPABASE_URL') ?? '';
const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY') ?? '';
const apnsKey = Deno.env.get('APNS_KEY') ?? '';
const apnsKeyId = Deno.env.get('APNS_KEY_ID') ?? '';
const apnsTeamId = Deno.env.get('APNS_TEAM_ID') ?? '';
const apnsTopic = Deno.env.get('APNS_TOPIC') ?? '';

if (!supabaseUrl || !serviceRoleKey) {
  throw new Error('Supabase environment is missing required keys.');
}
if (!apnsKey || !apnsKeyId || !apnsTeamId || !apnsTopic) {
  throw new Error('APNs environment is missing required keys.');
}

const admin = createClient(supabaseUrl, serviceRoleKey, {
  auth: { persistSession: false },
});

const APNS_HOSTS = {
  production: 'https://api.push.apple.com',
  sandbox: 'https://api.sandbox.push.apple.com',
} as const;

type Environment = keyof typeof APNS_HOSTS;

// ---------------------------------------------------------------------------
// Provider token
// ---------------------------------------------------------------------------

/// Apple rejects a provider token older than an hour and refuses one minted
/// more than once per 20 minutes, so it is neither safe to reuse forever nor
/// safe to mint per request. Cached for 40 minutes, comfortably inside both.
let cachedToken: { value: string; mintedAt: number } | null = null;
const TOKEN_TTL_MS = 40 * 60 * 1000;

function pemToPkcs8(pem: string): Uint8Array {
  const body = pem
    .replace(/-----BEGIN PRIVATE KEY-----/, '')
    .replace(/-----END PRIVATE KEY-----/, '')
    .replace(/\s+/g, '');
  const raw = atob(body);
  const bytes = new Uint8Array(raw.length);
  for (let i = 0; i < raw.length; i++) bytes[i] = raw.charCodeAt(i);
  return bytes;
}

function base64url(bytes: Uint8Array | string): string {
  const raw = typeof bytes === 'string'
    ? bytes
    : String.fromCharCode(...bytes);
  return btoa(raw).replace(/\+/g, '-').replace(/\//g, '_').replace(/=+$/, '');
}

async function providerToken(): Promise<string> {
  const now = Date.now();
  if (cachedToken && now - cachedToken.mintedAt < TOKEN_TTL_MS) {
    return cachedToken.value;
  }

  const key = await crypto.subtle.importKey(
    'pkcs8',
    pemToPkcs8(apnsKey),
    { name: 'ECDSA', namedCurve: 'P-256' },
    false,
    ['sign'],
  );

  const header = base64url(JSON.stringify({ alg: 'ES256', kid: apnsKeyId }));
  const claims = base64url(
    JSON.stringify({ iss: apnsTeamId, iat: Math.floor(now / 1000) }),
  );
  const signature = await crypto.subtle.sign(
    { name: 'ECDSA', hash: 'SHA-256' },
    key,
    new TextEncoder().encode(`${header}.${claims}`),
  );

  const value = `${header}.${claims}.${base64url(new Uint8Array(signature))}`;
  cachedToken = { value, mintedAt: now };
  return value;
}

// ---------------------------------------------------------------------------
// Delivery
// ---------------------------------------------------------------------------

interface PushPayload {
  title: string;
  body: string;
  route?: string;
  kind?: string;
  /// Groups the notification with the local ones of the same channel, so a push
  /// about a rank lands in the same thread as everything else in Progression.
  channel?: string;
}

async function deliver(
  token: string,
  environment: Environment,
  payload: PushPayload,
): Promise<{ token: string; status: number; reason?: string }> {
  const response = await fetch(
    `${APNS_HOSTS[environment]}/3/device/${token}`,
    {
      method: 'POST',
      headers: {
        authorization: `bearer ${await providerToken()}`,
        'apns-topic': apnsTopic,
        'apns-push-type': 'alert',
        // Progression pushes are not time-critical: 5 lets iOS group them with
        // the next delivery window rather than waking the device for each.
        'apns-priority': '5',
        'content-type': 'application/json',
      },
      body: JSON.stringify({
        aps: {
          alert: { title: payload.title, body: payload.body },
          sound: 'default',
          'thread-id': payload.channel ?? 'progression',
        },
        // Matches what the Dart NotificationRouter decodes for local ones, so a
        // tap lands the same way whoever sent it.
        payload: JSON.stringify({
          kind: payload.kind ?? 'push',
          route: payload.route ?? '/home',
        }),
      }),
    },
  );

  if (response.ok) return { token, status: response.status };

  let reason: string | undefined;
  try {
    reason = (await response.json())?.reason;
  } catch (_) {
    reason = undefined;
  }
  return { token, status: response.status, reason };
}

/// A token Apple has told us is dead stays dead. Leaving it in the table means
/// paying for a failed request on every future send, forever.
const DEAD_TOKEN_REASONS = new Set([
  'BadDeviceToken',
  'Unregistered',
  'DeviceTokenNotForTopic',
]);

Deno.serve(async (request) => {
  if (request.method !== 'POST') {
    return new Response('Method not allowed', { status: 405 });
  }

  // Callers are trusted server-side ones: another Edge Function, or a Postgres
  // trigger through pg_net. A user's own JWT must never reach here — being able
  // to name a recipient would be being able to push to anyone.
  const authorization = request.headers.get('authorization') ?? '';
  if (authorization !== `Bearer ${serviceRoleKey}`) {
    return new Response('Unauthorized', { status: 401 });
  }

  let input: { user_id?: string; title?: string; body?: string; route?: string;
    kind?: string; channel?: string };
  try {
    input = await request.json();
  } catch (_) {
    return new Response('Invalid JSON', { status: 400 });
  }

  const { user_id: userId, title, body } = input;
  if (!userId || !title || !body) {
    return new Response('user_id, title and body are required', { status: 400 });
  }

  const { data: devices, error } = await admin
    .from('device_tokens')
    .select('token, environment')
    .eq('created_by', userId);

  if (error) {
    return Response.json({ error: error.message }, { status: 500 });
  }
  if (!devices || devices.length === 0) {
    return Response.json({ sent: 0, reason: 'no devices' });
  }

  const results = await Promise.all(
    devices.map((device) =>
      deliver(device.token, device.environment as Environment, {
        title,
        body,
        route: input.route,
        kind: input.kind,
        channel: input.channel,
      })
    ),
  );

  const dead = results
    .filter((r) => r.reason && DEAD_TOKEN_REASONS.has(r.reason))
    .map((r) => r.token);
  if (dead.length > 0) {
    await admin.from('device_tokens').delete().in('token', dead);
  }

  return Response.json({
    sent: results.filter((r) => r.status === 200).length,
    failed: results.filter((r) => r.status !== 200),
    pruned: dead.length,
  });
});
