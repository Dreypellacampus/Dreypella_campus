/*
# Dispatch queue worker claims and new-offer alerts

Queue rows are claimed atomically by a trusted server worker. Newly published
offers notify active, available partners in-app and enqueue WhatsApp alerts.
*/

CREATE OR REPLACE FUNCTION public.claim_whatsapp_dispatch_messages(p_limit integer DEFAULT 25)
RETURNS TABLE(id uuid, recipient_phone text, message text, attempts integer)
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF auth.role() <> 'service_role' THEN
    RAISE EXCEPTION 'Service role required.' USING ERRCODE = '42501';
  END IF;

  RETURN QUERY
  WITH picked AS (
    SELECT q.id
    FROM public.whatsapp_notification_outbox q
    WHERE q.status IN ('pending', 'failed')
      AND q.attempts < 5
    ORDER BY q.created_at
    FOR UPDATE SKIP LOCKED
    LIMIT LEAST(GREATEST(COALESCE(p_limit, 25), 1), 100)
  )
  UPDATE public.whatsapp_notification_outbox q
  SET status = 'processing',
      attempts = q.attempts + 1,
      last_error = NULL
  FROM picked
  WHERE q.id = picked.id
  RETURNING q.id, q.recipient_phone, q.message, q.attempts;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.claim_whatsapp_dispatch_messages(integer) FROM PUBLIC, anon, authenticated;
GRANT EXECUTE ON FUNCTION public.claim_whatsapp_dispatch_messages(integer) TO service_role;

CREATE OR REPLACE FUNCTION public.notify_partners_of_new_dispatch_offer()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_partner record;
  v_event text;
BEGIN
  IF NEW.status <> 'open' OR (TG_OP = 'UPDATE' AND OLD.status = 'open') THEN
    RETURN NEW;
  END IF;

  v_event := 'dispatch-published:' || NEW.id::text;

  FOR v_partner IN
    SELECT id, user_id, full_name, whatsapp
    FROM public.delivery_partners
    WHERE active AND available
  LOOP
    INSERT INTO public.notifications(user_id, order_id, title, message)
    VALUES (
      v_partner.user_id,
      NEW.order_id,
      'New delivery available',
      'A new delivery job is available. Open your Dreypella Campus delivery dashboard to view and accept it.'
    );

    PERFORM public.enqueue_dispatch_whatsapp(
      v_event || ':' || v_partner.id::text,
      v_partner.whatsapp,
      'Dreypella Campus: A new delivery job is available. Open your delivery dashboard to review and accept it.'
    );
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_partners_of_new_dispatch_offer ON public.delivery_offers;
CREATE TRIGGER trg_notify_partners_of_new_dispatch_offer
  AFTER INSERT OR UPDATE OF status ON public.delivery_offers
  FOR EACH ROW EXECUTE FUNCTION public.notify_partners_of_new_dispatch_offer();

REVOKE EXECUTE ON FUNCTION public.notify_partners_of_new_dispatch_offer() FROM PUBLIC, anon, authenticated;
