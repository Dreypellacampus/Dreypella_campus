/*
# Manual bank transfer payment records for Campus orders

Customers can submit transfer references only after approving a quotation.
Administrators verify transfers; no payment gateway or automatic confirmation.
*/

CREATE TABLE IF NOT EXISTS public.campus_payment_settings (
  id boolean PRIMARY KEY DEFAULT true CHECK (id),
  bank_name text NOT NULL DEFAULT '',
  account_name text NOT NULL DEFAULT '',
  account_number text NOT NULL DEFAULT '',
  payment_instructions text NOT NULL DEFAULT '',
  updated_at timestamptz NOT NULL DEFAULT now()
);

INSERT INTO public.campus_payment_settings (id)
VALUES (true)
ON CONFLICT (id) DO NOTHING;

ALTER TABLE public.campus_payment_settings ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.campus_payment_settings TO authenticated;

DROP POLICY IF EXISTS campus_payment_settings_read ON public.campus_payment_settings;
CREATE POLICY campus_payment_settings_read ON public.campus_payment_settings
  FOR SELECT TO authenticated USING (true);

DROP POLICY IF EXISTS campus_payment_settings_admin_write ON public.campus_payment_settings;
CREATE POLICY campus_payment_settings_admin_write ON public.campus_payment_settings
  FOR ALL TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()));

GRANT INSERT, UPDATE ON public.campus_payment_settings TO authenticated;

CREATE TABLE IF NOT EXISTS public.order_payments (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  order_id uuid NOT NULL REFERENCES public.individual_orders(id) ON DELETE CASCADE,
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  amount_kobo bigint NOT NULL CHECK (amount_kobo >= 0),
  reference text NOT NULL UNIQUE CHECK (char_length(reference) BETWEEN 1 AND 160),
  sender_name text NOT NULL CHECK (char_length(btrim(sender_name)) BETWEEN 2 AND 120),
  sender_bank text NOT NULL DEFAULT '' CHECK (char_length(sender_bank) <= 100),
  customer_note text NOT NULL DEFAULT '' CHECK (char_length(customer_note) <= 500),
  status text NOT NULL DEFAULT 'awaiting_confirmation'
    CHECK (status IN ('awaiting_confirmation', 'confirmed', 'rejected')),
  admin_note text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE UNIQUE INDEX IF NOT EXISTS order_payments_one_pending_per_order
  ON public.order_payments(order_id) WHERE status = 'awaiting_confirmation';
CREATE INDEX IF NOT EXISTS order_payments_user_created_idx
  ON public.order_payments(user_id, created_at DESC);

ALTER TABLE public.order_payments ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.order_payments TO authenticated;

DROP POLICY IF EXISTS order_payments_customer_read ON public.order_payments;
CREATE POLICY order_payments_customer_read ON public.order_payments
  FOR SELECT TO authenticated USING (user_id = auth.uid());

DROP POLICY IF EXISTS order_payments_admin_read ON public.order_payments;
CREATE POLICY order_payments_admin_read ON public.order_payments
  FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()));

CREATE OR REPLACE FUNCTION public.submit_manual_order_payment(
  p_order_id uuid,
  p_sender_name text,
  p_sender_bank text,
  p_reference text,
  p_customer_note text
)
RETURNS uuid
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_amount numeric;
  v_payment_id uuid;
BEGIN
  IF auth.uid() IS NULL THEN
    RAISE EXCEPTION 'Sign in before submitting a transfer reference.' USING ERRCODE = '42501';
  END IF;

  SELECT q.amount INTO v_amount
  FROM public.quotations q
  JOIN public.individual_orders o ON o.id = q.order_id
  WHERE q.order_id = p_order_id
    AND o.user_id = auth.uid()
    AND q.status = 'Approved'
  FOR UPDATE OF q;

  IF v_amount IS NULL THEN
    RAISE EXCEPTION 'Approve the quotation before submitting payment.' USING ERRCODE = '22023';
  END IF;

  INSERT INTO public.order_payments (
    order_id, user_id, amount_kobo, reference, sender_name, sender_bank, customer_note
  )
  VALUES (
    p_order_id, auth.uid(), round(v_amount * 100)::bigint,
    left(btrim(p_reference), 160), left(btrim(p_sender_name), 120),
    left(btrim(coalesce(p_sender_bank, '')), 100), left(btrim(coalesce(p_customer_note, '')), 500)
  )
  RETURNING id INTO v_payment_id;

  RETURN v_payment_id;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.submit_manual_order_payment(uuid, text, text, text, text) FROM PUBLIC, anon;
GRANT EXECUTE ON FUNCTION public.submit_manual_order_payment(uuid, text, text, text, text) TO authenticated;
