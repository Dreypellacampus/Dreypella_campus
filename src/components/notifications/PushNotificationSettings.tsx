import { useEffect, useState } from 'react';
import { BellRing, BellOff } from 'lucide-react';
import Button from '@/components/ui/Button';
import { disablePushNotifications, enablePushNotifications, getPushSubscription, isPushSupported } from '@/lib/pushNotifications';

export default function PushNotificationSettings({ compact = false }: { compact?: boolean }) {
  const [enabled, setEnabled] = useState(false);
  const [busy, setBusy] = useState(false);
  const [message, setMessage] = useState<string | null>(null);
  const supported = isPushSupported();
  useEffect(() => {
    let active = true;
    getPushSubscription().then((subscription) => { if (active) setEnabled(Boolean(subscription)); }).catch(() => { if (active) setEnabled(false); });
    return () => { active = false; };
  }, []);
  const toggle = async () => {
    setBusy(true); setMessage(null);
    try {
      if (enabled) { await disablePushNotifications(); setEnabled(false); setMessage('Device notifications have been turned off.'); }
      else { await enablePushNotifications(); setEnabled(true); setMessage('This device is ready to receive order updates.'); }
    } catch (caught) { setMessage(caught instanceof Error ? caught.message : 'Notification settings could not be updated.'); }
    finally { setBusy(false); }
  };
  if (!supported) return <p className="text-xs leading-relaxed text-slate-500">Browser push is unavailable here. Use a supported browser over HTTPS.</p>;
  if (compact) return <div className="flex min-w-0 flex-col items-end gap-1 sm:flex-row sm:items-center"><Button variant={enabled ? "outline" : "primary"} onClick={toggle} disabled={busy} className="shrink-0 px-3 py-2 text-xs">{busy ? "Please wait..." : enabled ? "Alerts on · Turn off" : "Enable alerts"}</Button>{message && <span role="status" className="max-w-48 text-right text-[10px] leading-tight text-slate-500">{message}</span>}</div>;
  return <div className="flex flex-col gap-2 rounded-2xl border border-slate-200 bg-white p-4 sm:flex-row sm:items-center sm:justify-between">
    <div className="flex items-start gap-3"><span className="rounded-xl bg-navy-50 p-2 text-navy-800">{enabled ? <BellRing className="h-5 w-5" aria-hidden="true" /> : <BellOff className="h-5 w-5" aria-hidden="true" />}</span>
      <div><p className="text-sm font-bold text-navy-900">Phone notifications</p><p className="mt-1 text-xs leading-relaxed text-slate-600">{enabled ? 'This device is subscribed to Dreypella Campus updates.' : 'Allow this device to receive order and quotation updates.'}</p></div>
    </div>
    <Button variant={enabled ? 'outline' : 'primary'} onClick={toggle} disabled={busy} className="shrink-0 px-4 py-2 text-xs">{busy ? 'Please wait...' : enabled ? 'Turn off' : 'Enable notifications'}</Button>
    {message && <p role="status" className="text-xs text-slate-600 sm:basis-full">{message}</p>}
  </div>;
}
