import { type ReactNode } from 'react';
import { LogOut, ShieldAlert } from 'lucide-react';
import AdminSignIn from '@/components/admin/AdminSignIn';
import BulkRequestList from '@/components/admin/BulkRequestList';
import CustomerList from '@/components/admin/CustomerList';
import DeliveryPartnerManager from '@/components/admin/DeliveryPartnerManager';
import EnquiryInbox from '@/components/admin/EnquiryInbox';
import HostelManager from '@/components/admin/HostelManager';
import IndividualOrderList from '@/components/admin/IndividualOrderList';
import InstitutionManager from '@/components/admin/InstitutionManager';
import PriceManager from '@/components/admin/PriceManager';
import ServiceOverview from '@/components/admin/ServiceOverview';
import Button from '@/components/ui/Button';
import Logo from '@/components/ui/Logo';
import Link from '@/components/layout/Link';
import { useAdminSession } from '@/hooks/useAdminSession';
import { useUnansweredCount } from '@/hooks/useUnansweredCount';
import { signOut } from '@/lib/auth';
import AdminOrderAlerts from '@/components/admin/AdminOrderAlerts';
import PushNotificationSettings from '@/components/notifications/PushNotificationSettings';

export type AdminSection =
  | 'bulk-requests'
  | 'orders'
  | 'customers'
  | 'services'
  | 'pricing'
  | 'locations'
  | 'partners'
  | 'messages'
  | 'institutions';

const SECTIONS: { value: AdminSection; label: string }[] = [
  { value: 'bulk-requests', label: 'Bulk requests' },
  { value: 'orders', label: 'Individual orders' },
  { value: 'customers', label: 'Customers' },
  { value: 'services', label: 'Services' },
  { value: 'pricing', label: 'Prices' },
  { value: 'locations', label: 'Hostels' },
  { value: 'partners', label: 'Delivery partners' },
  { value: 'institutions', label: 'Institutions' },
  { value: 'messages', label: 'Messages' },
];

function AdminShell({ children, email, onSignOut, section }: { children: ReactNode; email?: string; onSignOut?: () => void; section?: AdminSection }) {
  const activeLabel = SECTIONS.find((item) => item.value === section)?.label ?? 'Secure access';
  return (
    <div className="min-h-screen bg-slate-50 lg:flex">
      {section && (
        <aside className="hidden w-64 shrink-0 flex-col bg-navy-950 px-5 py-7 text-white lg:flex">
          <Link to="/" aria-label="Dreypella Campus home" className="mb-10"><Logo tone="light" /></Link>
          <p className="mb-3 px-3 text-[10px] font-extrabold uppercase tracking-[0.2em] text-white/45">Operations</p>
          <nav aria-label="Admin sections" className="flex flex-col gap-1">
            {SECTIONS.map((item) => {
              const active = item.value === section;
              return <Link key={item.value} to={`/admin/${item.value}`} aria-current={active ? 'page' : undefined} className={`rounded-xl px-3 py-3 text-sm font-semibold transition ${active ? 'bg-white text-navy-950 shadow-sm' : 'text-white/75 hover:bg-white/10 hover:text-white'}`}>{item.label}</Link>;
            })}
          </nav>
          <div className="mt-auto border-t border-white/10 pt-5">
            <Link to="/" className="block px-3 py-2 text-xs font-semibold text-white/65 hover:text-white">View public website</Link>
            {onSignOut && <button type="button" onClick={onSignOut} className="mt-2 flex w-full items-center gap-2 rounded-xl px-3 py-3 text-left text-sm font-semibold text-white/85 hover:bg-white/10"><LogOut className="h-4 w-4" />Sign out</button>}
          </div>
        </aside>
      )}
      <div className="flex min-w-0 flex-1 flex-col">
        <header className="sticky top-0 z-20 border-b border-slate-200 bg-white/95 backdrop-blur">
          <div className="flex min-h-16 items-center justify-between gap-4 px-4 sm:px-6 lg:px-8">
            <div className="min-w-0">
              {!section && <Link to="/" aria-label="Back to website"><Logo /></Link>}
              <p className="truncate text-[10px] font-bold uppercase tracking-[0.18em] text-red-500">Dreypella Campus · Admin</p>
              <p className="truncate text-sm font-extrabold text-navy-950">{activeLabel}</p>
            </div>
            <div className="flex items-center gap-3">
              {section && onSignOut && <PushNotificationSettings compact />}
              {email && <span className="hidden max-w-56 truncate text-xs font-medium text-slate-500 sm:inline">{email}</span>}
              {onSignOut && <Button variant="outline" onClick={onSignOut} className="px-3 py-2 text-xs lg:hidden"><LogOut className="h-4 w-4" />Sign out</Button>}
            </div>
          </div>
          {section && <nav aria-label="Admin sections" className="flex gap-1 overflow-x-auto border-t border-slate-100 px-4 py-2 lg:hidden">{SECTIONS.map((item) => <Link key={item.value} to={`/admin/${item.value}`} className={`whitespace-nowrap rounded-full px-3 py-2 text-xs font-bold ${item.value === section ? 'bg-navy-950 text-white' : 'text-slate-600 hover:bg-slate-100'}`}>{item.label}</Link>)}</nav>}
        </header>
        <main className="w-full flex-1 px-4 py-7 sm:px-6 lg:px-9 lg:py-9">{children}</main>
      </div>
    </div>
  );
}

function Notice({ title, children }: { title: string; children: ReactNode }) {
  return (
    <div className="mx-auto flex max-w-md flex-col items-center gap-4 rounded-3xl border border-navy-100 bg-white p-8 text-center shadow-xl shadow-navy-900/5">
      <span className="flex h-12 w-12 items-center justify-center rounded-xl bg-red-50 text-red-500">
        <ShieldAlert className="h-5 w-5" aria-hidden="true" />
      </span>
      <h2 className="text-xl font-extrabold text-navy-900">{title}</h2>
      <div className="text-sm leading-relaxed text-navy-700">{children}</div>
    </div>
  );
}

function SectionContent({ section, onMessagesChanged }: { section: AdminSection; onMessagesChanged: () => void }) {
  if (section === 'bulk-requests') return <BulkRequestList />;
  if (section === 'orders') return <IndividualOrderList />;
  if (section === 'customers') return <CustomerList />;
  if (section === 'services') return <ServiceOverview />;
  if (section === 'pricing') return <PriceManager />;
  if (section === 'partners') return <DeliveryPartnerManager />;
  if (section === 'institutions') return <InstitutionManager />;
  if (section === 'messages') return <EnquiryInbox onChanged={onMessagesChanged} />;
  return <HostelManager />;
}

interface AdminPageProps {
  section: AdminSection;
}

export default function AdminPage({ section }: AdminPageProps) {
  const session = useAdminSession();
  const unanswered = useUnansweredCount(session.status === 'admin');
  const handleSignOut = async () => {
    try {
      await signOut();
    } catch {
      window.alert('Could not sign out. Please try again.');
    }
  };

  if (session.status === 'unconfigured') {
    return (
      <AdminShell>
        <Notice title="Database not connected">
          <p>
            The admin dashboard needs the website&apos;s database connection before it can load requests. Until it
            is connected, no bulk requests can be viewed or saved here.
          </p>
        </Notice>
      </AdminShell>
    );
  }

  if (session.status === 'loading') {
    return (
      <AdminShell>
        <p className="text-center text-sm text-navy-700">Checking access...</p>
      </AdminShell>
    );
  }

  if (session.status === 'signed-out') {
    return (
      <AdminShell>
        <AdminSignIn />
      </AdminShell>
    );
  }

  if (session.status === 'error') {
    return (
      <AdminShell>
        <Notice title="Access could not be checked">
          <p>Something went wrong while checking admin access. Refresh the page to try again.</p>
        </Notice>
      </AdminShell>
    );
  }

  if (session.status === 'forbidden') {
    return (
      <AdminShell email={session.email} onSignOut={handleSignOut}>
        <Notice title="No admin access">
          <p>
            This account is signed in but is not on the admin list. Ask the site owner to add your user ID to the
            admin list.
          </p>
        </Notice>
      </AdminShell>
    );
  }

  return (
    <AdminShell email={session.email} onSignOut={handleSignOut} section={section}>
      <div className="mx-auto flex w-full max-w-6xl flex-col gap-7">
        <div className="flex flex-col gap-2 rounded-3xl bg-gradient-to-r from-navy-950 to-navy-800 p-6 text-white shadow-lg shadow-navy-950/10 sm:p-8">
          <p className="text-xs font-bold uppercase tracking-[0.18em] text-red-300">Operations control centre</p>
          <h1 className="text-2xl font-extrabold sm:text-3xl">Campus operations</h1>
          <p className="max-w-2xl text-sm leading-relaxed text-white/70">Manage customer orders, delivery partners, institutions and service operations from one workspace.</p>
        </div>

        <Link
          to="/admin/messages"
          className="flex items-center justify-between gap-4 rounded-3xl border border-navy-100 bg-white p-5 shadow-sm transition hover:border-red-200 sm:p-6"
        >
          <div className="flex flex-col gap-1">
            <span className="text-xs font-bold uppercase tracking-wider text-navy-500">Unanswered messages</span>
            <span className="text-sm text-navy-700">Website enquiries waiting for a reply</span>
          </div>
          <span className="text-3xl font-extrabold text-red-500">{unanswered.count ?? '-'}</span>
        </Link>

        <AdminOrderAlerts />
        <SectionContent section={section} onMessagesChanged={unanswered.reload} />
      </div>
    </AdminShell>
  );
}
