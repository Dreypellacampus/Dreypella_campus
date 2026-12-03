/*
  Browser push notifications and administrator order alerts.

  - Stores one Web Push subscription per signed-in user/device.
  - Customers can access only their own subscriptions.
  - Service-role Edge Function is the only writer that can send pushes.
  - Every new individual order, including guest orders, creates an in-app
    notification for each configured main administrator.
*/
CREATE TABLE IF NOT EXISTS public.push_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  endpoint text NOT NULL UNIQUE,
  keys jsonb NOT NULL CHECK (
    jsonb_typeof(keys) = 'object'
    AND keys ? 'p256dh'
    AND keys ? 'auth'
  ),
  user_agent text,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS push_subscriptions_user_idx
  ON public.push_subscriptions (user_id);

ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.push_subscriptions TO authenticated;

DROP POLICY IF EXISTS push_subscriptions_select_own ON public.push_subscriptions;
CREATE POLICY push_subscriptions_select_own ON public.push_subscriptions
  FOR SELECT TO authenticated USING (auth.uid() = user_id);

DROP POLICY IF EXISTS push_subscriptions_insert_own ON public.push_subscriptions;
CREATE POLICY push_subscriptions_insert_own ON public.push_subscriptions
  FOR INSERT TO authenticated WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS push_subscriptions_update_own ON public.push_subscriptions;
CREATE POLICY push_subscriptions_update_own ON public.push_subscriptions
  FOR UPDATE TO authenticated USING (auth.uid() = user_id)
  WITH CHECK (auth.uid() = user_id);

DROP POLICY IF EXISTS push_subscriptions_delete_own ON public.push_subscriptions;
CREATE POLICY push_subscriptions_delete_own ON public.push_subscriptions
  FOR DELETE TO authenticated USING (auth.uid() = user_id);

CREATE OR REPLACE FUNCTION public.notify_admins_of_new_individual_order()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
BEGIN
  INSERT INTO public.notifications (user_id, order_id, title, message)
  SELECT
    au.user_id,
    NEW.id,
    'New order received',
    'A new ' || COALESCE(NULLIF(NEW.service_title, ''), 'service') ||
      ' order (' || COALESCE(NEW.reference, 'reference pending') ||
      ') has been placed. Open the admin dashboard to review it.'
  FROM public.admin_users au
  WHERE au.user_id IS NOT NULL;

  RETURN NEW;
END;
$$;

REVOKE EXECUTE ON FUNCTION public.notify_admins_of_new_individual_order()
  FROM PUBLIC, anon, authenticated;

DROP TRIGGER IF EXISTS trg_notify_admins_new_individual_order
  ON public.individual_orders;

CREATE TRIGGER trg_notify_admins_new_individual_order
  AFTER INSERT ON public.individual_orders
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_admins_of_new_individual_order();
