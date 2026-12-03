import { createClient } from 'npm:@supabase/supabase-js@2';
import * as webpush from 'jsr:@negrel/webpush@0.5.0';

type PushKeys = { p256dh: string; auth: string };
type StoredSubscription = {
  id: string;
  user_id: string;
  endpoint: string;
  keys: PushKeys;
};

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type, x-supabase-api-version, x-supabase-client-platform, x-supabase-client-version',
  'Access-Control-Allow-Methods': 'POST, OPTIONS',
};

function json(data: unknown, status = 200) {
  return new Response(JSON.stringify(data), {
    status,
    headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
}

function base64UrlToBytes(value: string): Uint8Array {
  const normalized = value.replace(/-/g, '+').replace(/_/g, '/');
  const padded = normalized + '='.repeat((4 - normalized.length % 4) % 4);
  const binary = atob(padded);
  return Uint8Array.from(binary, (char) => char.charCodeAt(0));
}

function bytesToBase64Url(value: Uint8Array): string {
  let binary = '';
  for (const byte of value) binary += String.fromCharCode(byte);
  return btoa(binary).replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
}

function standardBase64ToBase64Url(value: string): string {
  return value.replace(/\+/g, '-').replace(/\//g, '_').replace(/=/g, '');
}

function convertVapidKeysToJwk(publicKey: string, privateKey: string) {
  const publicBytes = base64UrlToBytes(publicKey);
  const privateBytes = base64UrlToBytes(privateKey);
  if (publicBytes.length !== 65 || publicBytes[0] !== 4 || privateBytes.length !== 32) {
    throw new Error('The configured VAPID keys are not valid P-256 keys.');
  }
  const x = bytesToBase64Url(publicBytes.slice(1, 33));
  const y = bytesToBase64Url(publicBytes.slice(33, 65));
  const d = bytesToBase64Url(privateBytes);
  return {
    publicKey: { kty: 'EC', crv: 'P-256', alg: 'ES256', x, y, key_ops: ['verify'], ext: true },
    privateKey: { kty: 'EC', crv: 'P-256', alg: 'ES256', x, y, d, key_ops: ['sign'], ext: true },
  };
}

async function getApplicationServer() {
  const publicKey = Deno.env.get('VAPID_PUBLIC_KEY');
  const privateKey = Deno.env.get('VAPID_PRIVATE_KEY');
  if (!publicKey || !privateKey) throw new Error('VAPID keys are not configured.');
  const vapidKeys = await webpush.importVapidKeys(
    convertVapidKeysToJwk(publicKey, privateKey),
    { extractable: false },
  );
  return {
    publicKey,
    server: await webpush.ApplicationServer.new({
      contactInformation: Deno.env.get('VAPID_SUBJECT') || 'https://dreypellacampus.github.io/Dreypella_campus/',
      vapidKeys,
    }),
  };
}

Deno.serve(async (request: Request) => {
  if (request.method === 'OPTIONS') return new Response(null, { status: 204, headers: corsHeaders });
  if (request.method !== 'POST') return json({ error: 'POST required.' }, 405);

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!supabaseUrl || !anonKey || !serviceRoleKey) {
    return json({ error: 'Supabase function environment is incomplete.' }, 503);
  }

  const authorization = request.headers.get('Authorization') ?? '';
  const isDatabaseWebhook = authorization === `Bearer ${serviceRoleKey}` || request.headers.get('apikey') === serviceRoleKey;
  let body: Record<string, unknown>;
  try {
    body = await request.json();
  } catch {
    return json({ error: 'A valid JSON body is required.' }, 400);
  }

  const admin = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  if (isDatabaseWebhook) {
    const record = body.record as Record<string, unknown> | undefined;
    if (!record || typeof record.user_id !== 'string') {
      return json({ skipped: true, reason: 'Notification has no user recipient.' });
    }
    const { data: subscriptions, error } = await admin
      .from('push_subscriptions')
      .select('id,user_id,endpoint,keys')
      .eq('user_id', record.user_id);
    if (error) return json({ error: 'Could not load push subscriptions.' }, 500);
    if (!subscriptions?.length) return json({ sent: 0, reason: 'No subscribed devices.' });

    const { server } = await getApplicationServer();
    const payload = JSON.stringify({
      title: typeof record.title === 'string' ? record.title : 'Dreypella Campus update',
      body: typeof record.message === 'string' ? record.message : 'You have a new notification.',
      url: 'notifications',
      tag: typeof record.id === 'string' ? record.id : 'campus-update',
    });

    const results: { id: string; sent: boolean }[] = [];
    for (const item of subscriptions as StoredSubscription[]) {
      try {
        const subscription = {
          endpoint: item.endpoint,
          keys: {
            p256dh: standardBase64ToBase64Url(item.keys.p256dh),
            auth: standardBase64ToBase64Url(item.keys.auth),
          },
        };
        await server.subscribe(subscription).pushTextMessage(payload, {});
        results.push({ id: item.id, sent: true });
      } catch (error) {
        const status = typeof error === 'object' && error !== null && 'status' in error
          ? Number((error as { status: unknown }).status)
          : 0;
        if (status === 404 || status === 410) {
          await admin.from('push_subscriptions').delete().eq('id', item.id);
        }
        console.error('Web Push delivery failed for subscription', item.id, error);
        results.push({ id: item.id, sent: false });
      }
    }
    return json({ sent: results.filter((item) => item.sent).length, attempted: results.length });
  }

  const userClient = createClient(supabaseUrl, anonKey, {
    global: { headers: { Authorization: authorization } },
    auth: { persistSession: false, autoRefreshToken: false },
  });
  const { data: userData, error: userError } = await userClient.auth.getUser();
  const user = userData.user;
  if (userError || !user) return json({ error: 'Sign in to manage device notifications.' }, 401);

  const action = body.action;
  if (action === 'config') {
    const publicKey = Deno.env.get('VAPID_PUBLIC_KEY');
    if (!publicKey) return json({ error: 'Push notifications are not configured yet.' }, 503);
    return json({ publicKey });
  }

  if (action === 'subscribe') {
    const subscription = body.subscription as {
      endpoint?: unknown;
      keys?: { p256dh?: unknown; auth?: unknown };
    } | undefined;
    if (
      !subscription ||
      typeof subscription.endpoint !== 'string' ||
      !subscription.endpoint.startsWith('https://') ||
      typeof subscription.keys?.p256dh !== 'string' ||
      typeof subscription.keys?.auth !== 'string'
    ) return json({ error: 'The browser subscription is incomplete.' }, 400);

    const { error } = await admin.from('push_subscriptions').upsert({
      user_id: user.id,
      endpoint: subscription.endpoint,
      keys: subscription.keys,
      user_agent: request.headers.get('user-agent')?.slice(0, 500) ?? null,
      updated_at: new Date().toISOString(),
    }, { onConflict: 'endpoint' });
    if (error) return json({ error: 'The device could not be registered.' }, 500);
    return json({ subscribed: true });
  }

  if (action === 'unsubscribe') {
    const endpoint = body.endpoint;
    if (typeof endpoint !== 'string' || !endpoint.startsWith('https://')) {
      return json({ error: 'A valid subscription endpoint is required.' }, 400);
    }
    const { error } = await admin.from('push_subscriptions')
      .delete().eq('user_id', user.id).eq('endpoint', endpoint);
    if (error) return json({ error: 'The device could not be removed.' }, 500);
    return json({ subscribed: false });
  }

  return json({ error: 'Unsupported push action.' }, 400);
});
