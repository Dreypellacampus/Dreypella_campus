/*
# Partner availability and dispatch offer lifecycle

Availability is separate from admin approval. Partners can pause new offers while
keeping access to deliveries they have already accepted. New/previous partners
start unavailable until they opt in.

Open offers are withdrawn automatically when an admin assigns the order directly
or the order is no longer Ready for Delivery.
*/

ALTER TABLE public.delivery_partners
  ADD COLUMN IF NOT EXISTS available boolean NOT NULL DEFAULT false;

DROP POLICY IF EXISTS delivery_offers_partner_read_open ON public.delivery_offers;
CREATE POLICY delivery_offers_partner_read_open ON public.delivery_offers
  FOR SELECT TO authenticated
  USING (
    status = 'open'
    AND EXISTS (
      SELECT 1 FROM public.delivery_partners dp
      WHERE dp.user_id = auth.uid() AND dp.active AND dp.available
    )
  );

CREATE OR REPLACE FUNCTION public.partner_set_delivery_availability(p_available boolean)
RETURNS boolean
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_partner_id uuid;
BEGIN
  UPDATE public.delivery_partners
  SET available = p_available
  WHERE user_id = auth.uid() AND active
  RETURNING id INTO v_partner_id;

  IF v_partner_id IS NULL THEN
    RAISE EXCEPTION 'Only an active delivery partner can change availability.' USING ERRCODE = '42501';
  END IF;

  RETURN p_available;
END;
$$;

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
BEGIN
  SELECT id INTO v_partner_id
  FROM public.delivery_partners
  WHERE user_id = auth.uid() AND active AND available
  FOR UPDATE;

  IF v_partner_id IS NULL THEN
    RAISE EXCEPTION 'Turn on your availability before accepting a dispatch job.' USING ERRCODE = '42501';
  END IF;

  SELECT order_id, fee, status
    INTO v_order_id, v_fee, v_status
  FROM public.delivery_offers
  WHERE id = p_offer_id
  FOR UPDATE;

  IF v_order_id IS NULL OR v_status <> 'open' THEN
    RAISE EXCEPTION 'This dispatch offer is no longer available.' USING ERRCODE = 'P0002';
  END IF;

  PERFORM 1
  FROM public.individual_orders
  WHERE id = v_order_id AND status = 'Ready for Delivery'
  FOR UPDATE;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'This order is no longer ready for delivery.' USING ERRCODE = '22023';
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

CREATE OR REPLACE FUNCTION public.withdraw_open_delivery_offer_after_assignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  UPDATE public.delivery_offers
  SET status = 'withdrawn', updated_at = now()
  WHERE order_id = NEW.order_id AND status = 'open';
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_withdraw_open_offer_after_assignment ON public.delivery_assignments;
CREATE TRIGGER trg_withdraw_open_offer_after_assignment
  AFTER INSERT ON public.delivery_assignments
  FOR EACH ROW EXECUTE FUNCTION public.withdraw_open_delivery_offer_after_assignment();

CREATE OR REPLACE FUNCTION public.withdraw_open_delivery_offer_when_order_changes()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NEW.status IS DISTINCT FROM OLD.status AND NEW.status <> 'Ready for Delivery' THEN
    UPDATE public.delivery_offers
    SET status = 'withdrawn', updated_at = now()
    WHERE order_id = NEW.id AND status = 'open';
  END IF;
  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_withdraw_open_offer_when_order_changes ON public.individual_orders;
CREATE TRIGGER trg_withdraw_open_offer_when_order_changes
  AFTER UPDATE OF status ON public.individual_orders
  FOR EACH ROW EXECUTE FUNCTION public.withdraw_open_delivery_offer_when_order_changes();

REVOKE EXECUTE ON FUNCTION public.partner_set_delivery_availability(boolean) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_set_delivery_availability(boolean) TO authenticated;
REVOKE EXECUTE ON FUNCTION public.partner_accept_delivery_offer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.partner_accept_delivery_offer(uuid) TO authenticated;
