/*
# Secure WhatsApp outbox completion and retry results

Only the trusted service role can mark claimed messages sent or failed.
Failed messages can be retried by the queue claim worker up to its retry cap.
*/

CREATE OR REPLACE FUNCTION public.complete_whatsapp_dispatch_message(
  p_id uuid,
  p_sent boolean,
  p_error text DEFAULT NULL
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.role() <> 'service_role' THEN
    RAISE EXCEPTION 'Service role required.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.whatsapp_notification_outbox
  SET status = CASE WHEN p_sent THEN 'sent' ELSE 'failed' END,
      sent_at = CASE WHEN p_sent THEN now() ELSE NULL END,
      last_error = CASE WHEN p_sent THEN NULL ELSE left(COALESCE(p_error, 'WhatsApp provider rejected the message.'), 1000) END
  WHERE id = p_id AND status = 'processing';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'The WhatsApp message is not currently claimed.' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.complete_whatsapp_dispatch_message(uuid, boolean, text) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.complete_whatsapp_dispatch_message(uuid, boolean, text) TO service_role;
