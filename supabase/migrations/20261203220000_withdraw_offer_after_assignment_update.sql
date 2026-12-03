/*
# Withdraw an open dispatch offer when an admin changes an assignment

The assignment panel uses an upsert. When an existing assignment is changed,
Postgres fires UPDATE rather than INSERT, so both operations must withdraw any
open offer for that order.
*/

DROP TRIGGER IF EXISTS trg_withdraw_open_offer_after_assignment ON public.delivery_assignments;
CREATE TRIGGER trg_withdraw_open_offer_after_assignment
  AFTER INSERT OR UPDATE ON public.delivery_assignments
  FOR EACH ROW EXECUTE FUNCTION public.withdraw_open_delivery_offer_after_assignment();
