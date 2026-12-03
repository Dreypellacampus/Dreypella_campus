/*
# Queue WhatsApp updates when an individual Campus order changes status

Customer-facing status notifications remain in the website notification centre.
This adds WhatsApp delivery through the existing secure outbox worker.
*/

CREATE OR REPLACE FUNCTION public.enqueue_order_status_whatsapp()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_event_key text;
  v_message text;
BEGIN
  IF NEW.status IS NOT DISTINCT FROM OLD.status THEN
    RETURN NEW;
  END IF;

  v_event_key := 'order-status:' || NEW.id::text || ':' ||
    lower(replace(NEW.status, ' ', '-')) || ':' ||
    COALESCE(NEW.updated_at::text, now()::text);

  v_message := CASE NEW.status
    WHEN 'Accepted' THEN 'Your order has been accepted.'
    WHEN 'Processing' THEN 'Work on your order has started.'
    WHEN 'Ready for Delivery' THEN 'Your order is ready for delivery.'
    WHEN 'Delivered' THEN 'Your order has been marked as delivered.'
    WHEN 'Cancelled' THEN 'Your order has been cancelled.'
    ELSE 'Your order status is now ' || lower(NEW.status) || '.'
  END;

  PERFORM public.enqueue_dispatch_whatsapp(
    v_event_key,
    NEW.whatsapp,
    'Dreypella Campus: ' || v_message || ' Order reference: ' || NEW.reference ||
    ' Please open the website to view the latest details.'
  );

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_enqueue_order_status_whatsapp ON public.individual_orders;
CREATE TRIGGER trg_enqueue_order_status_whatsapp
  AFTER UPDATE OF status ON public.individual_orders
  FOR EACH ROW
  WHEN (OLD.status IS DISTINCT FROM NEW.status)
  EXECUTE FUNCTION public.enqueue_order_status_whatsapp();

REVOKE EXECUTE ON FUNCTION public.enqueue_order_status_whatsapp() FROM PUBLIC, anon, authenticated;
