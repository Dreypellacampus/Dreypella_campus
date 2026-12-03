const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
  'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
};

Deno.serve((request: Request) => {
  if (request.method === 'OPTIONS') {
    return new Response('ok', { headers: corsHeaders });
  }

  if (request.method !== 'GET' && request.method !== 'POST') {
    return Response.json(
      { error: 'GET or POST required.' },
      { status: 405, headers: corsHeaders },
    );
  }

  const publicKey = Deno.env.get('VAPID_PUBLIC_KEY');
  if (!publicKey) {
    return Response.json(
      { error: 'Push notifications are not configured yet.' },
      { status: 503, headers: corsHeaders },
    );
  }

  return Response.json({ publicKey }, { headers: corsHeaders });
});
