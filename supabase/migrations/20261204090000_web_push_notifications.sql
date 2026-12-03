/*
  Web push notification foundation for Dreypella Campus.

  - Stores browser push endpoints per authenticated user.
  - Keeps subscription credentials private behind row-level security.
  - Creates admin in-app alerts for every new individual order, including guest orders.
  - Adds institution-aware announcement records for the banner system.
  - A database webhook on notifications INSERT invokes send-web-push.
*/

CREATE TABLE IF NOT EXISTS public.push_subscriptions (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  user_id uuid NOT NULL REFERENCES auth.users(id) ON DELETE CASCADE,
  endpoint text NOT NULL UNIQUE CHECK (char_length(endpoint) BETWEEN 20 AND 4096),
  p256dh text NOT NULL CHECK (char_length(p256dh) BETWEEN 20 AND 256),
  auth text NOT NULL CHECK (char_length(auth) BETWEEN 10 AND 256),
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now()
);

CREATE INDEX IF NOT EXISTS push_subscriptions_user_idx
  ON public.push_subscriptions(user_id);

ALTER TABLE public.push_subscriptions ENABLE ROW LEVEL SECURITY;
REVOKE ALL ON public.push_subscriptions FROM anon, authenticated;
GRANT SELECT, INSERT, UPDATE, DELETE ON public.push_subscriptions TO authenticated;

DROP POLICY IF EXISTS push_subscriptions_select_own ON public.push_subscriptions;
CREATE POLICY push_subscriptions_select_own
  ON public.push_subscriptions FOR SELECT TO authenticated
  USING (user_id = auth.uid());

DROP POLICY IF EXISTS push_subscriptions_insert_own ON public.push_subscriptions;
CREATE POLICY push_subscriptions_insert_own
  ON public.push_subscriptions FOR INSERT TO authenticated
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS push_subscriptions_update_own ON public.push_subscriptions;
CREATE POLICY push_subscriptions_update_own
  ON public.push_subscriptions FOR UPDATE TO authenticated
  USING (user_id = auth.uid())
  WITH CHECK (user_id = auth.uid());

DROP POLICY IF EXISTS push_subscriptions_delete_own ON public.push_subscriptions;
CREATE POLICY push_subscriptions_delete_own
  ON public.push_subscriptions FOR DELETE TO authenticated
  USING (user_id = auth.uid());

CREATE OR REPLACE FUNCTION public.notify_admins_of_individual_order()
RETURNS trigger
LANGUAGE plpgsql
SECURITY DEFINER
SET search_path = public
AS $$
DECLARE
  v_admin record;
  v_customer text;
BEGIN
  v_customer := COALESCE(NULLIF(btrim(NEW.customer_name), ''), 'A customer');

  FOR v_admin IN
    SELECT user_id FROM public.admin_users
  LOOP
    INSERT INTO public.notifications(user_id, order_id, title, message)
    VALUES (
      v_admin.user_id,
      NEW.id,
      'New order received',
      v_customer || ' placed a ' || COALESCE(NEW.service_title, 'service') ||
        ' order (' || COALESCE(NEW.reference, 'reference pending') || '). Open the admin orders page to review it.'
    );
  END LOOP;

  RETURN NEW;
END;
$$;

DROP TRIGGER IF EXISTS trg_notify_admins_individual_order ON public.individual_orders;
CREATE TRIGGER trg_notify_admins_individual_order
  AFTER INSERT ON public.individual_orders
  FOR EACH ROW
  EXECUTE FUNCTION public.notify_admins_of_individual_order();

REVOKE EXECUTE ON FUNCTION public.notify_admins_of_individual_order() FROM PUBLIC, anon, authenticated;

CREATE TABLE IF NOT EXISTS public.announcements (
  id uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  title text NOT NULL CHECK (char_length(btrim(title)) BETWEEN 2 AND 120),
  message text NOT NULL CHECK (char_length(btrim(message)) BETWEEN 2 AND 600),
  target_institution_id uuid REFERENCES public.institutions(id) ON DELETE CASCADE,
  active_from timestamptz NOT NULL DEFAULT now(),
  active_until timestamptz,
  is_active boolean NOT NULL DEFAULT true,
  created_by uuid REFERENCES auth.users(id) ON DELETE SET NULL,
  created_at timestamptz NOT NULL DEFAULT now(),
  updated_at timestamptz NOT NULL DEFAULT now(),
  CHECK (active_until IS NULL OR active_until > active_from)
);

CREATE INDEX IF NOT EXISTS announcements_active_window_idx
  ON public.announcements(is_active, active_from, active_until);

ALTER TABLE public.announcements ENABLE ROW LEVEL SECURITY;
GRANT SELECT ON public.announcements TO anon, authenticated;
GRANT INSERT, UPDATE, DELETE ON public.announcements TO authenticated;

DROP POLICY IF EXISTS announcements_public_active_read ON public.announcements;
CREATE POLICY announcements_public_active_read
  ON public.announcements FOR SELECT TO anon, authenticated
  USING (
    is_active = true
    AND active_from <= now()
    AND (active_until IS NULL OR active_until > now())
  );

DROP POLICY IF EXISTS announcements_admin_read_all ON public.announcements;
CREATE POLICY announcements_admin_read_all
  ON public.announcements FOR SELECT TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()));

DROP POLICY IF EXISTS announcements_admin_insert ON public.announcements;
CREATE POLICY announcements_admin_insert
  ON public.announcements FOR INSERT TO authenticated
  WITH CHECK (
    EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid())
    AND (created_by IS NULL OR created_by = auth.uid())
  );

DROP POLICY IF EXISTS announcements_admin_update ON public.announcements;
CREATE POLICY announcements_admin_update
  ON public.announcements FOR UPDATE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()))
  WITH CHECK (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()));

DROP POLICY IF EXISTS announcements_admin_delete ON public.announcements;
CREATE POLICY announcements_admin_delete
  ON public.announcements FOR DELETE TO authenticated
  USING (EXISTS (SELECT 1 FROM public.admin_users au WHERE au.user_id = auth.uid()));
