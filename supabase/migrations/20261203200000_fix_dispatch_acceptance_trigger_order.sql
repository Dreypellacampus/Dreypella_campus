/*
# Fix partner acceptance trigger ordering

The assignment audit/offer trigger must not withdraw the offer while the
partner-acceptance RPC is in the middle of claiming it. The RPC sets a
transaction-local flag before inserting the assignment. Admin/manual
assignments still withdraw any open offer.
*/

CREATE OR REPLACE FUNCTION public.withdraw_open_delivery_offer_after_assignment()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF current_setting('app.dispatch_accepting_offer', true) = 'true' THEN
    RETURN NEW;
  END IF;

  UPDATE public.delivery_offers
  SET status = 'withdrawn', updated_at = now()
  WHERE order_id = NEW.order_id AND status = 'open';
  RETURN NEW;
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

  PERFORM set_config('app.dispatch_accepting_offer', 'true', true);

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
