export const LOCATION_CHANGE_EVENT = 'app:location-change';

const BASE_PATH = import.meta.env.BASE_URL.replace(/\/$/, '');

export function withBasePath(path: string): string {
  if (!path.startsWith('/') || path.startsWith('//')) return path;
  if (!BASE_PATH || BASE_PATH === '/') return path;
  return `${BASE_PATH}${path}`;
}

export function currentLocation(): string {
  let pathname = window.location.pathname;
  if (BASE_PATH && BASE_PATH !== '/' && (pathname === BASE_PATH || pathname.startsWith(`${BASE_PATH}/`))) {
    pathname = pathname.slice(BASE_PATH.length) || '/';
  }
  return `${pathname}${window.location.search}`;
}

export function navigate(path: string, options: { replace?: boolean } = {}): void {
  const target = withBasePath(path);
  if (options.replace) {
    window.history.replaceState(null, '', target);
  } else {
    window.history.pushState(null, '', target);
    window.scrollTo(0, 0);
  }
  window.dispatchEvent(new Event(LOCATION_CHANGE_EVENT));
}

export function safeNextPath(value: string | null): string {
  if (!value || !value.startsWith('/') || value.startsWith('//')) return '/dashboard';
  return value;
}
