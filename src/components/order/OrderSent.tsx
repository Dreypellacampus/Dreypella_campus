import { CheckCircle2 } from 'lucide-react';
import Button from '@/components/ui/Button';

export type OrderSaveState = 'saving' | 'saved' | 'failed' | 'unavailable';

const SAVE_MESSAGES: Record<OrderSaveState, { signedIn: string; guest: string }> = {
  saving: {
    signedIn: 'We are securely recording your order.',
    guest: 'We are securely recording your order with our team.',
  },
  saved: {
    signedIn: 'Your order is saved to your account. You can follow its progress under My orders.',
    guest: 'Your order has been recorded. Keep your reference number so you can identify it when contacting our team.',
  },
  failed: {
    signedIn: 'We could not save your order. Please try again or contact our team with your reference number.',
    guest: 'We could not save your order. Please try again or contact our team with your reference number.',
  },
  unavailable: {
    signedIn: 'The website database is not connected, so your order has not been submitted.',
    guest: 'The website database is not connected, so your order has not been submitted.',
  },
};

interface OrderSentProps {
  reference: string;
  saveState: OrderSaveState;
  signedIn: boolean;
  onStartAgain: () => void;
  onClose: () => void;
  whatsappUrl: string;
}

export default function OrderSent({ reference, saveState, signedIn, onStartAgain, onClose, whatsappUrl }: OrderSentProps) {
  const message = SAVE_MESSAGES[saveState][signedIn ? 'signedIn' : 'guest'];
  const saved = saveState === 'saved';

  return (
    <div className="flex flex-col items-center gap-5 py-6 text-center">
      <span className={`flex h-16 w-16 items-center justify-center rounded-full ${saved ? 'bg-emerald-50 text-emerald-600' : 'bg-red-50 text-red-500'}`}>
        <CheckCircle2 className="h-9 w-9" aria-hidden="true" />
      </span>
      <div>
        <h3 className="text-xl font-extrabold text-navy-900">
          {saveState === 'saving' ? 'Submitting your order' : saved ? 'Order received' : 'Order not submitted'}
        </h3>
        <p className="mx-auto mt-3 max-w-md text-sm leading-relaxed text-navy-700 sm:text-base">
          {message}
        </p>
      </div>

      <div className="rounded-2xl bg-mist px-6 py-4">
        <p className="text-xs font-bold uppercase tracking-wider text-navy-600">Your reference</p>
        <p className="mt-1 text-lg font-extrabold tracking-wide text-navy-900">{reference}</p>
      </div>

      <p role="status" className="max-w-md text-xs leading-relaxed text-navy-600">
        Your order is saved on the website. WhatsApp has not been sent yet. Tap below, then press Send in WhatsApp to notify Dreypella.
      </p>

      {saved && (
        <a href={whatsappUrl} target="_blank" rel="noopener noreferrer" className="inline-flex w-full items-center justify-center gap-2 rounded-full bg-[#25D366] px-6 py-3 text-sm font-extrabold text-white transition hover:bg-[#1fb85a] sm:w-auto">
          Notify Dreypella on WhatsApp
        </a>
      )}

      <div className="flex w-full flex-col gap-3 sm:w-auto sm:flex-row">
        <Button variant="outline" onClick={onStartAgain} className="w-full sm:w-auto">
          Place another order
        </Button>
        <Button variant="outline" onClick={onClose} className="w-full sm:w-auto">
          Close
        </Button>
      </div>
    </div>
  );
}
