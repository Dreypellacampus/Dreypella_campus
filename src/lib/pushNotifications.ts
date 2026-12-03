import { getSupabase } from '@/lib/supabase';

export function isPushSupported(): boolean {
  return typeof window !== 'undefined' && 'serviceWorker' in navigator &&
    'PushManager' in window && 'Notification' in window && window.isSecureContext;
}
export async function getPushSubscription(): Promise<PushSubscription | null> {
  if (!isPushSupported()) return null;
  return (await navigator.serviceWorker.ready).pushManager.getSubscription();
}
export async function enablePushNotifications(): Promise<void> {
  if (!isPushSupported()) throw new Error('This browser does not support web push notifications.');
  if (Notification.permission === 'denied') throw new Error('Notifications are blocked in browser settings. Allow them for this website, then try again.');
  const permission = Notification.permission === 'granted' ? 'granted' : await Notification.requestPermission();
  if (permission !== 'granted') throw new Error('Notification permission was not granted.');
  const supabase = getSupabase();
  const { data: sessionData } = await supabase.auth.getSession();
  if (!sessionData.session) throw new Error('Please sign in before enabling device notifications.');
  const { data: config, error: configError } = await supabase.functions.invoke('web-push', { body: { action: 'config' } });
  if (configError || typeof config?.publicKey !== 'string') throw new Error(configError?.message || 'Push notifications are not configured yet.');
  const registration = await navigator.serviceWorker.ready;
  let subscription = await registration.pushManager.getSubscription();
  if (!subscription) {
    const padding = '='.repeat((4 - config.publicKey.length % 4) % 4);
    const raw = window.atob((config.publicKey + padding).replace(/-/g, '+').replace(/_/g, '/'));
    const applicationServerKey = Uint8Array.from(raw, (char) => char.charCodeAt(0));
    subscription = await registration.pushManager.subscribe({ userVisibleOnly: true, applicationServerKey });
  }
  const { error } = await supabase.functions.invoke('web-push', { body: { action: 'subscribe', subscription: subscription.toJSON() } });
  if (error) {
    await subscription.unsubscribe();
    throw new Error(error.message || 'This device could not be registered for notifications.');
  }
}
export async function disablePushNotifications(): Promise<void> {
  const subscription = await getPushSubscription();
  if (!subscription) return;
  const { error } = await getSupabase().functions.invoke('web-push', { body: { action: 'unsubscribe', endpoint: subscription.endpoint } });
  if (error) throw new Error(error.message || 'This device could not be removed.');
  await subscription.unsubscribe();
}
