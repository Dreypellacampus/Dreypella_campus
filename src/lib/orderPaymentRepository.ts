import { getSupabase } from '@/lib/supabase';

export interface CampusPaymentSettings {
  bank_name: string;
  account_name: string;
  account_number: string;
  payment_instructions: string;
}

export interface OrderPayment {
  id: string;
  amount_kobo: number;
  reference: string;
  sender_name: string;
  sender_bank: string;
  customer_note: string;
  status: 'awaiting_confirmation' | 'confirmed' | 'rejected';
  admin_note: string | null;
  created_at: string;
}

export async function fetchCampusPaymentSettings(): Promise<CampusPaymentSettings | null> {
  const { data, error } = await getSupabase()
    .from('campus_payment_settings')
    .select('bank_name, account_name, account_number, payment_instructions')
    .eq('id', true)
    .maybeSingle();
  if (error) throw new Error('Payment instructions could not be loaded.');
  return data as CampusPaymentSettings | null;
}

export async function fetchOrderPayments(orderId: string): Promise<OrderPayment[]> {
  const { data, error } = await getSupabase()
    .from('order_payments')
    .select('id, amount_kobo, reference, sender_name, sender_bank, customer_note, status, admin_note, created_at')
    .eq('order_id', orderId)
    .order('created_at', { ascending: false });
  if (error) throw new Error('Payment submissions could not be loaded.');
  return (data ?? []) as OrderPayment[];
}

export async function submitManualOrderPayment(input: {
  orderId: string;
  senderName: string;
  senderBank: string;
  transferReference: string;
  customerNote: string;
}): Promise<void> {
  const { error } = await getSupabase().rpc('submit_manual_order_payment', {
    p_order_id: input.orderId,
    p_sender_name: input.senderName.trim(),
    p_sender_bank: input.senderBank.trim(),
    p_reference: input.transferReference.trim(),
    p_customer_note: input.customerNote.trim(),
  });
  if (error) throw new Error(error.message || 'Transfer details could not be submitted.');
}

export async function reviewOrderPayment(paymentId: string, decision: 'confirmed' | 'rejected', adminNote: string): Promise<void> {
  const { error } = await getSupabase().rpc('admin_review_order_payment', {
    p_payment_id: paymentId,
    p_decision: decision,
    p_admin_note: adminNote.trim(),
  });
  if (error) throw new Error(error.message || 'Payment review could not be saved.');
}
