/*
# Dispatch audit and consistent locking

Record who created, changed, reassigned or removed delivery assignments and
when. Record offer lifecycle changes. Lock the order before its offer during
acceptance, matching the order-status trigger lock order.
*/

CREATE TABLE IF NOT EXISTS public.delivery_assignment_events (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL,
  partner_id uuid,
  fee integer,
  action text NOT NULL CHECK (action IN ('assigned', 'reassigned', 'removed')),
  actor_user_id uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  occurred_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS delivery_assignment_events_order_idx
  ON public.delivery_assignment_events (order_id, occurred_at DESC);

ALTER TABLE public.delivery_assignment_events ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.delivery_assignment_events FROM anon, authenticated;
GRANT SELECT ON public.delivery_assignment_events TO authenticated;

DROP POLICY IF EXISTS delivery_assignment_events_admin_read ON public.delivery_assignment_events;
CREATE POLICY delivery_assignment_events_admin_read
  ON public.delivery_assignment_events FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()));

CREATE OR REPLACE FUNCTION public.log_delivery_assignment_change()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_action text;
BEGIN
  IF TG_OP = 'INSERT' THEN
    v_action := 'assigned';
    INSERT INTO public.delivery_assignment_events(order_id, partner_id, fee, action, actor_user_id)
    VALUES (NEW.order_id, NEW.partner_id, NEW.fee, v_action, auth.uid());
    RETURN NEW;
  ELSIF TG_OP = 'UPDATE' THEN
    IF NEW.partner_id IS DISTINCT FROM OLD.partner_id OR NEW.fee IS DISTINCT FROM OLD.fee THEN
      v_action := 'reassigned';
      INSERT INTO public.delivery_assignment_events(order_id, partner_id, fee, action, actor_user_id)
      VALUES (NEW.order_id, NEW.partner_id, NEW.fee, v_action, auth.uid());
    END IF;
    RETURN NEW;
  ELSE
    INSERT INTO public.delivery_assignment_events(order_id, partner_id, fee, action, actor_user_id)
    VALUES (OLD.order_id, OLD.partner_id, OLD.fee, 'removed', auth.uid());
    RETURN OLD;
  END IF;
END;
$$;

DROP TRIGGER IF EXISTS trg_log_delivery_assignment_change ON public.delivery_assignments;
CREATE TRIGGER trg_log_delivery_assignment_change
  AFTER INSERT OR UPDATE OR DELETE ON public.delivery_assignments
  FOR EACH ROW EXECUTE FUNCTION public.log_delivery_assignment_change();

CREATE OR REPLACE FUNCTION public.partner_accept_delivery_offer(p_offer_id uuid)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_partner_id uuid;
  v_order_id uuid;
  v_fee integer;
  v_status text;
  v_order_status text;
BEGIN
  SELECT id INTO v_partner_id
  FROM public.delivery_partners
  WHERE user_id = auth.uid() AND active AND available
  FOR UPDATE;

  IF v_partner_id IS NULL THEN
    RAISE EXCEPTION 'Turn on your availability before accepting a dispatch job.' USING ERRCODE = '42501';
  END IF;

  SELECT order_id INTO v_order_id
  FROM public.delivery_offers
  WHERE id = p_offer_id;

  IF v_order_id IS NULL THEN
    RAISE EXCEPTION 'This dispatch offer no longer exists.' USING ERRCODE = 'P0002';
  END IF;

  SELECT status INTO v_order_status
  FROM public.individual_orders
  WHERE id = v_order_id
  FOR UPDATE;

  IF v_order_status IS DISTINCT FROM 'Ready for Delivery' THEN
    RAISE EXCEPTION 'This order is no longer ready for delivery.' USING ERRCODE = '22023';
  END IF;

  SELECT order_id, fee, status
    INTO v_order_id, v_fee, v_status
  FROM public.delivery_offers
  WHERE id = p_offer_id
  FOR UPDATE;

  IF v_order_id IS NULL OR v_status <> 'open' THEN
    RAISE EXCEPTION 'This dispatch offer has already been accepted or withdrawn.' USING ERRCODE = 'P0002';
  END IF;

  IF EXISTS (SELECT 1 FROM public.delivery_assignments WHERE order_id = v_order_id) THEN
    RAISE EXCEPTION 'This order has already been assigned.' USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.delivery_assignments (order_id, partner_id, fee, assigned_at)
  VALUES (v_order_id, v_partner_id, v_fee, now());

  UPDATE public.delivery_offers
  SET status = 'accepted',
      accepted_by = v_partner_id,
      accepted_at = now(),
      updated_at = now()
  WHERE id = p_offer_id AND status = 'open';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'This dispatch offer has already been accepted.' USING ERRCODE = '23505';
  END IF;

  RETURN v_order_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.partner_accept_delivery_offer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_accept_delivery_offer(uuid) TO authenticated;
