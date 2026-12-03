import { useEffect, useState } from 'react';
import { Bell, CheckCheck } from 'lucide-react';
import { fetchNotifications, markNotificationsRead, type NotificationRow } from '@/lib/notificationRepository';

export default function AdminOrderAlerts() {
  const [items, setItems] = useState<NotificationRow[]>([]);
  const [busy, setBusy] = useState(false);
  const [error, setError] = useState<string | null>(null);
  const load = () => fetchNotifications().then(setItems).catch((caught: unknown) => setError(caught instanceof Error ? caught.message : 'Admin alerts could not be loaded.'));
  useEffect(() => { load(); }, []);
  const unread = items.filter((item) => !item.read_at);
  const markAll = async () => {
    if (!unread.length) return;
    setBusy(true); setError(null);
    try { await markNotificationsRead(unread.map((item) => item.id)); load(); }
    catch (caught) { setError(caught instanceof Error ? caught.message : 'Alerts could not be updated.'); }
    finally { setBusy(false); }
  };
  return <section className="rounded-3xl border border-amber-200 bg-amber-50/70 p-5 sm:p-6">
    <div className="flex items-center justify-between gap-3"><div className="flex items-center gap-2"><Bell className="h-5 w-5 text-amber-700" aria-hidden="true" /><h2 className="text-sm font-extrabold text-navy-950">Order alerts</h2>{unread.length > 0 && <span className="rounded-full bg-red-600 px-2 py-0.5 text-xs font-bold text-white">{unread.length} new</span>}</div>
      {unread.length > 0 && <button type="button" onClick={markAll} disabled={busy} className="inline-flex items-center gap-1 text-xs font-bold text-navy-800 disabled:opacity-50"><CheckCheck className="h-4 w-4" />{busy ? 'Updating...' : 'Mark all read'}</button>}
    </div>
    {error && <p role="alert" className="mt-3 text-xs text-red-700">{error}</p>}
    {items.length === 0 && !error && <p className="mt-3 text-xs text-slate-600">No order alerts yet. New customer orders will appear here.</p>}
    <ul className="mt-3 flex flex-col divide-y divide-amber-200/70">{items.slice(0, 6).map((item) => <li key={item.id} className="py-3"><p className="text-sm font-bold text-navy-900">{item.title}</p><p className="mt-1 text-xs leading-relaxed text-slate-700">{item.message}</p><p className="mt-1 text-[10px] text-slate-500">{new Date(item.created_at).toLocaleString()}</p></li>)}</ul>
  </section>;
}
