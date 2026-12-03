/*
# Dispatch in-app notifications and WhatsApp delivery queue

The database records dispatch events and creates in-app notifications for the
customer, assigned partner and administrators. WhatsApp messages are queued
server-side; a Supabase Edge Function delivers them using server secrets.
No WhatsApp credentials are stored in the browser or in this migration.
*/

CREATE TABLE IF NOT EXISTS public.whatsapp_notification_outbox (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  event_key text NOT NULL,
  recipient_phone text NOT NULL,
  message text NOT NULL CHECK (char_length(message) BETWEEN 1 AND 1500),
  status text NOT NULL DEFAULT 'pending' CHECK (status IN ('pending', 'processing', 'sent', 'failed')),
  attempts integer NOT NULL DEFAULT 0,
  last_error text,
  created_at timestamptz NOT NULL DEFAULT now(),
  sent_at timestamptz,
  UNIQUE (event_key, recipient_phone)
);

CREATE INDEX IF NOT EXISTS whatsapp_outbox_pending_idx
  ON public.whatsapp_notification_outbox (status, created_at)
  WHERE status IN ('pending', 'failed');

ALTER TABLE public.whatsapp_notification_outbox ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.whatsapp_notification_outbox FROM anon, authenticated;

CREATE OR REPLACE FUNCTION public.enqueue_dispatch_whatsapp(p_event_key text, p_phone text, p_message text)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF p_phone IS NULL OR btrim(p_phone) = '' OR p_message IS NULL OR btrim(p_message) = '' THEN
    RETURN;
  END IF;
  INSERT INTO public.whatsapp_notification_outbox(event_key, recipient_phone, message)
  VALUES (p_event_key, p_phone, left(p_message, 1500))
  ON CONFLICT (event_key, recipient_phone) DO NOTHING;
END;
$$;

CREATE OR REPLACE FUNCTION public.notify_dispatch_offer_accepted()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_order record;
  v_partner record;
  v_admin record;
  v_event text;
BEGIN
  IF NEW.status <> 'accepted' OR OLD.status = 'accepted' OR NEW.accepted_by IS NULL THEN
    RETURN NEW;
  END IF;

  SELECT id, user_id, reference, service_title, customer_name, whatsapp
  INTO v_order
  FROM public.individual_orders
  WHERE id = NEW.order_id;

  SELECT id, user_id, full_name, whatsapp
  INTO v_partner
  FROM public.delivery_partners
  WHERE id = NEW.accepted_by;

  IF v_order.id IS NULL OR v_partner.id IS NULL THEN
    RETURN NEW;
  END IF;

  v_event := 'dispatch-accepted:' || NEW.id::text;

  IF v_order.user_id IS NOT NULL THEN
    INSERT INTO public.notifications(user_id, order_id, title, message)
    VALUES (
      v_order.user_id,
      NEW.order_id,
      'Delivery partner assigned',
      'A delivery partner has accepted your order ' || v_order.reference || '. You can follow updates in My orders.'
    );
  END IF;

  IF v_partner.user_id IS NOT NULL THEN
    INSERT INTO public.notifications(user_id, order_id, title, message)
    VALUES (
      v_partner.user_id,
      NEW.order_id,
      'Dispatch accepted',
      'You accepted delivery ' || v_order.reference || '. Open your delivery dashboard for the order details.'
    );
  END IF;

  FOR v_admin IN SELECT user_id FROM public.admin_users LOOP
    INSERT INTO public.notifications(user_id, order_id, title, message)
    VALUES (
      v_admin.user_id,
      NEW.order_id,
      'Dispatch partner accepted',
      v_partner.full_name || ' accepted delivery ' || v_order.reference || '.'
    );
  END LOOP;

  PERFORM public.enqueue_dispatch_whatsapp(
    v_event || ':customer',
    v_order.whatsapp,
    'Dreypella Campus: A delivery partner has accepted your order ' || v_order.reference || '. Please follow updates on the website.'
  );

  PERFORM public.enqueue_dispatch_whatsapp(
    v_event || ':partner',
    v_partner.whatsapp,
    'Dreypella Campus: You accepted delivery ' || v_order.reference || '. Please open your delivery dashboard for details.'
  );

  FOR v_admin IN SELECT whatsapp FROM public.delivery_partners WHERE false LOOP
    NULL;
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_dispatch_offer_accepted ON public.delivery_offers;
CREATE TRIGGER trg_notify_dispatch_offer_accepted
  AFTER UPDATE OF status ON public.delivery_offers
  FOR EACH ROW EXECUTE FUNCTION public.notify_dispatch_offer_accepted();

REVOKE EXECUTE ON FUNCTION public.enqueue_dispatch_whatsapp(text, text, text) FROM PUBLIC, anon, authenticated;
REVOKE EXECUTE ON FUNCTION public.notify_dispatch_offer_accepted() FROM PUBLIC, anon, authenticated;
