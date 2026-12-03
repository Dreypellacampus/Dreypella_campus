CREATE OR REPLACE FUNCTION public.admin_review_order_payment(
  p_payment_id uuid,
  p_decision text,
  p_admin_note text DEFAULT ''
)
RETURNS void
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_payment public.order_payments%ROWTYPE;
BEGIN
  IF NOT EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()) THEN
    RAISE EXCEPTION 'Administrator access required.' USING ERRCODE = '42501';
  END IF;

  IF p_decision NOT IN ('confirmed', 'rejected') THEN
    RAISE EXCEPTION 'Choose confirm or reject.' USING ERRCODE = '22023';
  END IF;

  UPDATE public.order_payments
  SET status = p_decision,
      admin_note = left(btrim(coalesce(p_admin_note, '')), 500),
      updated_at = now()
  WHERE id = p_payment_id AND status = 'awaiting_confirmation'
  RETURNING * INTO v_payment;

  IF NOT FOUND THEN
    RAISE EXCEPTION 'This payment is no longer awaiting review.' USING ERRCODE = 'P0002';
  END IF;

  INSERT INTO public.notifications (user_id, order_id, title, message)
  VALUES (
    v_payment.user_id,
    v_payment.order_id,
    CASE WHEN p_decision = 'confirmed' THEN 'Payment confirmed' ELSE 'Payment needs attention' END,
    CASE WHEN p_decision = 'confirmed'
      THEN 'Your bank transfer for order payment has been verified.'
      ELSE 'Your bank transfer could not be confirmed. Please check the administrator note and contact Dreypella Campus.'
    END
  );
END;
$$;

REVOKE EXECUTE ON FUNCTION public.admin_review_order_payment(uuid, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.admin_review_order_payment(uuid, text, text) TO authenticated;
