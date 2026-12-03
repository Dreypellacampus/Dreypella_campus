import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';

type QueueMessage = {
  id: string;
  recipient_phone: string;
  message: string;
  attempts: number;
};

const corsHeaders = {
  'Access-Control-Allow-Origin': '*',
  'Access-Control-Allow-Headers': 'authorization, x-client-info, apikey, content-type',
};

function toE164Nigeria(value: string): string {
  const digits = value.replace(/\D/g, '');
  if (digits.startsWith('234') && digits.length === 13) return digits;
  if (digits.startsWith('0') && digits.length === 11) return `234${digits.slice(1)}`;
  if (digits.length === 10) return `234${digits}`;
  throw new Error('Invalid Nigerian WhatsApp phone number.');
}

Deno.serve(async (request: Request) => {
  if (request.method === 'OPTIONS') return new Response('ok', { headers: corsHeaders });
  if (request.method !== 'POST') {
    return new Response(JSON.stringify({ error: 'POST required.' }), {
      status: 405, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }

  const workerSecret = Deno.env.get('DISPATCH_WORKER_SECRET');
  const suppliedSecret = request.headers.get('x-dispatch-worker-secret');
  if (!workerSecret || !suppliedSecret || suppliedSecret !== workerSecret) {
    return new Response(JSON.stringify({ error: 'Unauthorized worker request.' }), {
      status: 401, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }

  const supabaseUrl = Deno.env.get('SUPABASE_URL');
  const serviceRoleKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  const accessToken = Deno.env.get('WHATSAPP_ACCESS_TOKEN');
  const phoneNumberId = Deno.env.get('WHATSAPP_PHONE_NUMBER_ID');
  const apiVersion = Deno.env.get('WHATSAPP_API_VERSION') ?? 'v22.0';

  if (!supabaseUrl || !serviceRoleKey || !accessToken || !phoneNumberId) {
    return new Response(JSON.stringify({ error: 'WhatsApp worker secrets are not configured.' }), {
      status: 503, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }

  const supabase = createClient(supabaseUrl, serviceRoleKey, {
    auth: { persistSession: false, autoRefreshToken: false },
  });

  const { data: messages, error: claimError } = await supabase.rpc('claim_whatsapp_dispatch_messages', {
    p_limit: 25,
  });

  if (claimError) {
    return new Response(JSON.stringify({ error: 'Could not claim WhatsApp messages.' }), {
      status: 500, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
    });
  }

  const results: { id: string; status: 'sent' | 'failed'; error?: string }[] = [];

  for (const message of (messages ?? []) as QueueMessage[]) {
    try {
      const recipient = toE164Nigeria(message.recipient_phone);
      const providerResponse = await fetch(`https://graph.facebook.com/${apiVersion}/${phoneNumberId}/messages`, {
        method: 'POST',
        headers: {
          Authorization: `Bearer ${accessToken}`,
          'Content-Type': 'application/json',
        },
        body: JSON.stringify({
          messaging_product: 'whatsapp',
          recipient_type: 'individual',
          to: recipient,
          type: 'text',
          text: { preview_url: false, body: message.message },
        }),
      });

      if (!providerResponse.ok) {
        const providerBody = await providerResponse.text();
        throw new Error(`WhatsApp provider returned ${providerResponse.status}: ${providerBody.slice(0, 500)}`);
      }

      const { error: completeError } = await supabase.rpc('complete_whatsapp_dispatch_message', {
        p_id: message.id,
        p_sent: true,
        p_error: null,
      });
      if (completeError) throw new Error('Message sent but queue completion could not be recorded.');
      results.push({ id: message.id, status: 'sent' });
    } catch (caught) {
      const reason = caught instanceof Error ? caught.message : 'Unknown WhatsApp delivery error.';
      await supabase.rpc('complete_whatsapp_dispatch_message', {
        p_id: message.id,
        p_sent: false,
        p_error: reason,
      });
      results.push({ id: message.id, status: 'failed', error: reason });
    }
  }

  return new Response(JSON.stringify({ claimed: messages?.length ?? 0, results }), {
    status: 200, headers: { ...corsHeaders, 'Content-Type': 'application/json' },
  });
});
