/*
# Open dispatch offers for Campus individual orders

Admins publish eligible Ready for Delivery orders to the active partner pool.
Partners can view open offers and accept one from the website. The acceptance
function locks the offer row so only the first partner can win it.
*/

CREATE TABLE IF NOT EXISTS public.delivery_offers (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL UNIQUE REFERENCES public.individual_orders(id) ON DELETE CASCADE,
  fee integer NOT NULL CHECK (fee >= 0 AND fee <= 100000000),
  status text NOT NULL DEFAULT 'open' CHECK (status IN ('open', 'accepted', 'withdrawn')),
  published_by uuid NOT NULL REFERENCES auth.users(id),
  published_at timestamptz NOT NULL DEFAULT now(),
  accepted_by uuid REFERENCES public.delivery_partners(id),
  accepted_at timestamptz,
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (
    (status = 'accepted' AND accepted_by IS NOT NULL AND accepted_at IS NOT NULL)
    OR (status <> 'accepted' AND accepted_by IS NULL AND accepted_at IS NULL)
  )
);

CREATE INDEX IF NOT EXISTS delivery_offers_open_published_idx
  ON public.delivery_offers (status, published_at DESC);

ALTER TABLE public.delivery_offers ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.delivery_offers FROM anon, authenticated;
GRANT SELECT ON public.delivery_offers TO authenticated;

DROP POLICY IF EXISTS delivery_offers_admin_read ON public.delivery_offers;
CREATE POLICY delivery_offers_admin_read ON public.delivery_offers
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()));

DROP POLICY IF EXISTS delivery_offers_partner_read_open ON public.delivery_offers;
CREATE POLICY delivery_offers_partner_read_open ON public.delivery_offers
  FOR SELECT TO authenticated
  USING (
    status = 'open'
    AND EXISTS (
      SELECT 1 FROM public.delivery_partners dp
      WHERE dp.user_id = auth.uid() AND dp.active
    )
  );

DROP POLICY IF EXISTS partner_select_orders_for_open_offers ON public.individual_orders;
CREATE POLICY partner_select_orders_for_open_offers ON public.individual_orders
  FOR SELECT TO authenticated
  USING (
    EXISTS (
      SELECT 1
      FROM public.delivery_offers offer
      JOIN public.delivery_partners dp ON dp.user_id = auth.uid() AND dp.active
      WHERE offer.order_id = individual_orders.id AND offer.status = 'open'
    )
  );

CREATE OR REPLACE FUNCTION public.admin_publish_delivery_offer(p_order_id uuid, p_fee integer)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_offer_id uuid;
  v_status text;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.admin_users WHERE user_id = auth.uid()) THEN
    RAISE EXCEPTION 'Admin access required.' USING ERRCODE = '42501';
  END IF;

  IF p_fee IS NULL OR p_fee < 0 OR p_fee > 100000000 THEN
    RAISE EXCEPTION 'Enter a valid delivery fee.' USING ERRCODE = '22023';
  END IF;

  SELECT status INTO v_status
  FROM public.individual_orders
  WHERE id = p_order_id
  FOR UPDATE;

  IF v_status IS DISTINCT FROM 'Ready for Delivery' THEN
    RAISE EXCEPTION 'Only orders marked Ready for Delivery can be shared with dispatch partners.' USING ERRCODE = '22023';
  END IF;

  IF EXISTS (
    SELECT 1 FROM public.delivery_assignments
    WHERE order_id = p_order_id AND delivered_at IS NULL
  ) THEN
    RAISE EXCEPTION 'This order is already assigned to a delivery partner.' USING ERRCODE = '23505';
  END IF;

  INSERT INTO public.delivery_offers (order_id, fee, status, published_by, published_at, accepted_by, accepted_at, updated_at)
  VALUES (p_order_id, p_fee, 'open', auth.uid(), now(), NULL, NULL, now())
  ON CONFLICT (order_id) DO UPDATE
    SET fee = EXCLUDED.fee,
        status = 'open',
        published_by = EXCLUDED.published_by,
        published_at = now(),
        accepted_by = NULL,
        accepted_at = NULL,
        updated_at = now()
    WHERE public.delivery_offers.status <> 'accepted'
  RETURNING id INTO v_offer_id;

  IF v_offer_id IS NULL THEN
    RAISE EXCEPTION 'This offer has already been accepted.' USING ERRCODE = '23505';
  END IF;

  RETURN v_offer_id;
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
  WHERE user_id = auth.uid() AND active;

  IF v_partner_id IS NULL THEN
    RAISE EXCEPTION 'Active delivery partner access is required.' USING ERRCODE = '42501';
  END IF;

  SELECT order_id, fee, status
    INTO v_order_id, v_fee, v_status
  FROM public.delivery_offers
  WHERE id = p_offer_id
  FOR UPDATE;

  IF v_order_id IS NULL OR v_status <> 'open' THEN
    RAISE EXCEPTION 'This dispatch offer is no longer available.' USING ERRCODE = 'P0002';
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
  WHERE id = p_offer_id;

  RETURN v_order_id;
END;
$$;

CREATE OR REPLACE FUNCTION public.admin_withdraw_delivery_offer(p_offer_id uuid)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.admin_users WHERE user_id = auth.uid()) THEN
    RAISE EXCEPTION 'Admin access required.' USING ERRCODE = '42501';
  END IF;

  UPDATE public.delivery_offers
  SET status = 'withdrawn', updated_at = now()
  WHERE id = p_offer_id AND status = 'open';

  IF NOT FOUND THEN
    RAISE EXCEPTION 'Only an open offer can be withdrawn.' USING ERRCODE = 'P0002';
  END IF;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.admin_publish_delivery_offer(uuid, integer) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.partner_accept_delivery_offer(uuid) FROM PUBLIC, anon;
REVOKE EXECUTE ON FUNCTION public.admin_withdraw_delivery_offer(uuid) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_publish_delivery_offer(uuid, integer) TO authenticated;
GRANT EXECUTE ON FUNCTION public.partner_accept_delivery_offer(uuid) TO authenticated;
GRANT EXECUTE ON FUNCTION public.admin_withdraw_delivery_offer(uuid) TO authenticated;
