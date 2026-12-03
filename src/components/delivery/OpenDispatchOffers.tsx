import { useEffect, useState } from 'react';
import { CheckCircle2, Package, RefreshCw } from 'lucide-react';
import Button from '@/components/ui/Button';
import { formatDeliveryLines } from '@/lib/deliveryLocation';
import { formatNaira } from '@/lib/format';
import { acceptDeliveryOffer, fetchOpenDeliveryOffers, type PartnerAssignment } from '@/lib/deliveryPartnerRepository';

export default function OpenDispatchOffers({ onAccepted }: { onAccepted: () => void }) {
  const [offers, setOffers] = useState<PartnerAssignment[]>([]);
  const [loading, setLoading] = useState(true);
  const [busyOrder, setBusyOrder] = useState<string | null>(null);
  const [error, setError] = useState<string | null>(null);
  const [notice, setNotice] = useState<string | null>(null);

  const refresh = async () => {
    setLoading(true);
    setError(null);
    try {
      setOffers(await fetchOpenDeliveryOffers());
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'Offers could not be loaded.');
    } finally {
      setLoading(false);
    }
  };

  useEffect(() => { void refresh(); }, []);

  const accept = async (orderId: string) => {
    setBusyOrder(orderId);
    setError(null);
    setNotice(null);
    try {
      await acceptDeliveryOffer(orderId);
      setNotice('You accepted the delivery. It is now in your assigned deliveries.');
      await refresh();
      onAccepted();
    } catch (caught) {
      setError(caught instanceof Error ? caught.message : 'This offer could not be accepted.');
      await refresh();
    } finally {
      setBusyOrder(null);
    }
  };

  return (
    <section className="flex flex-col gap-4">
      <div className="flex flex-wrap items-center justify-between gap-3">
        <div>
          <h2 className="text-lg font-extrabold text-navy-900">Available dispatch jobs</h2>
          <p className="text-sm text-navy-600">Accept a delivery directly on the website. The first partner to accept gets the job.</p>
        </div>
        <button type="button" onClick={() => void refresh()} className="inline-flex items-center gap-2 rounded-full border border-navy-200 px-4 py-2 text-sm font-bold text-navy-900">
          <RefreshCw className="h-4 w-4" aria-hidden="true" /> Refresh
        </button>
      </div>
      {error && <p role="alert" className="rounded-2xl bg-red-50 p-3 text-sm font-semibold text-red-700">{error}</p>}
      {notice && <p role="status" className="rounded-2xl bg-emerald-50 p-3 text-sm font-semibold text-emerald-800">{notice}</p>}
      {loading && <p className="text-sm text-navy-600">Loading available jobs...</p>}
      {!loading && offers.length === 0 && <p className="rounded-3xl border border-dashed border-navy-200 bg-white p-6 text-sm text-navy-700">No open dispatch jobs at the moment. Refresh later to check again.</p>}
      <ul className="flex flex-col gap-3">
        {offers.map((offer) => (
          <li key={offer.orderId} className="flex flex-col gap-4 rounded-3xl border border-navy-100 bg-white p-5">
            <div className="flex flex-wrap items-start justify-between gap-3">
              <div>
                <p className="text-xs font-bold uppercase tracking-wider text-navy-500">{offer.order.reference}</p>
                <h3 className="mt-1 flex items-center gap-2 text-base font-extrabold text-navy-900"><Package className="h-4 w-4 text-red-500" />{offer.order.service_title}</h3>
              </div>
              <p className="text-lg font-extrabold text-navy-900">{formatNaira(offer.fee)}</p>
            </div>
            <div className="grid gap-3 text-sm text-navy-800 sm:grid-cols-2">
              <div><p className="font-bold">Customer</p><p>{offer.order.customer_name}</p></div>
              <div><p className="font-bold">Delivery destination</p>{formatDeliveryLines(offer.order.delivery_location).map(line => <p key={line}>{line}</p>)}</div>
            </div>
            <Button onClick={() => void accept(offer.orderId)} disabled={busyOrder !== null} className="w-fit px-5 py-2.5 text-sm">
              {busyOrder === offer.orderId ? 'Accepting...' : <><CheckCircle2 className="h-4 w-4" /> Accept this delivery</>}
            </Button>
          </li>
        ))}
      </ul>
    </section>
  );
}
