import { Suspense, useEffect, useState, type ReactNode } from 'react'
import { Link, NavLink, Outlet, useLocation } from 'react-router'
import { getCurrentCycle, type Cycle } from './api'
import { clearApiCache } from './apiCache'
import { usePullToRefresh } from './usePullToRefresh'
import { preloadPages } from './lazyPage'
import PageSkeleton from './components/PageSkeleton'
import { daysLeftLabel } from './display'
import { formatRange } from './dates'
import AppBanner from './components/AppBanner'
import {
  BrandMark,
  ChartIcon,
  GearIcon,
  HomeIcon,
  LogoutIcon,
  MoreIcon,
  OverviewIcon,
  PiggyIcon,
  PlusIcon,
  ReceiptIcon,
  RepeatIcon,
  TagIcon,
  UsersIcon,
  WalletIcon,
} from './components/icons'

type Props = {
  email: string
  onLogout: () => void
  loggingOut: boolean
  // A one-off message for the top of the page, with an OK button.
  flash?: string | null
  // The shared, read-only demo account.
  demo?: boolean
  onDismissFlash?: () => void
}

const SIDE_LINKS: { to: string; label: string; icon: ReactNode; end?: boolean }[] = [
  { to: '/', label: 'Overview', icon: <OverviewIcon />, end: true },
  { to: '/expenses', label: 'Expenses', icon: <ReceiptIcon /> },
  { to: '/budgets', label: 'Budgets', icon: <WalletIcon /> },
  { to: '/goals', label: 'Goals', icon: <PiggyIcon /> },
  { to: '/recurring', label: 'Recurring', icon: <RepeatIcon /> },
  { to: '/friends', label: 'Friends', icon: <UsersIcon /> },
  { to: '/net-worth', label: 'Net worth', icon: <WalletIcon /> },
  { to: '/reports', label: 'Reports', icon: <ChartIcon /> },
  { to: '/categories', label: 'Categories', icon: <TagIcon /> },
  { to: '/settings', label: 'Settings', icon: <GearIcon /> },
]

// Wide screens: a sidebar with every page, the current cycle and Add Expense. Phones and tablets:
// a floating tab bar in thumb reach with Add in the middle; the other pages live under More.
export default function AppShell({ email, onLogout, loggingOut, flash, onDismissFlash, demo = false }: Props) {
  const { pathname } = useLocation()
  const inMoreSection = ['/more', '/budgets', '/goals', '/recurring', '/subscriptions', '/categories', '/settings', '/friends', '/import', '/net-worth'].some((path) =>
    pathname.startsWith(path),
  )
  // Pull to refresh: forget the cached answers and mount the page again, so it loads fresh.
  const [refreshCount, setRefreshCount] = useState(0)
  const pull = usePullToRefresh(() => {
    clearApiCache()
    setRefreshCount((n) => n + 1)
  })
  // The sidebar's cycle card. Refreshed on each page change, so a new cycle shows up without a reload.
  const [cycle, setCycle] = useState<Cycle | null>(null)
  useEffect(() => {
    let cancelled = false
    getCurrentCycle()
      .then((c) => {
        if (!cancelled) setCycle(c)
      })
      .catch(() => {})
    return () => {
      cancelled = true
    }
  }, [pathname, refreshCount])

  // Signed in and on screen: fetch the other pages' code while the browser is idle.
  useEffect(() => preloadPages(), [])

  // A new page starts at the top, like an app screen; a link to a section (#bonus-title) still
  // scrolls to it once the page has loaded.
  useEffect(() => {
    if (!window.location.hash) window.scrollTo(0, 0)
  }, [pathname])

  return (
    <div className="shell">
      <div
        className={`pull-indicator${pull.ready ? ' ready' : ''}`}
        style={{ transform: `translate(-50%, ${pull.distance - 48}px)`, opacity: pull.distance > 0 ? 1 : 0 }}
        aria-hidden="true"
      >
        {pull.ready ? 'Release to refresh' : 'Pull to refresh'}
      </div>
      <aside className="sidebar">
        <Link to="/" className="brand" aria-label="Fifty30 home">
          <BrandMark />
          <span className="brand-name">
            <strong>Fifty30</strong>
            <small>50 / 30 / 20</small>
          </span>
        </Link>
        <nav className="sidenav" aria-label="Main">
          {SIDE_LINKS.map((l) => (
            <NavLink key={l.to} to={l.to} end={l.end}>
              {l.icon}
              {l.label}
            </NavLink>
          ))}
        </nav>
        <div className="sidebar-foot">
          {cycle && (
            <div className="cycle-card">
              <p className="label">Current pay cycle</p>
              <strong className="num">{formatRange(cycle.periodStart, cycle.periodEnd)}</strong>
              <p className="left">{daysLeftLabel(cycle.periodEnd)}</p>
            </div>
          )}
          <Link to="/add" className="button add-button">
            <PlusIcon size={18} />
            Add Expense
          </Link>
          <div className="account-row">
            <span className="email" title={email}>
              {email}
            </span>
            <button
              type="button"
              className="icon-plain"
              onClick={onLogout}
              disabled={loggingOut}
              aria-label="Log out"
              title="Log out"
            >
              <LogoutIcon size={18} />
            </button>
          </div>
        </div>
      </aside>

      <div className="main">
        <main className="page">
          <AppBanner />
          {demo && (
            <div className="demo-banner" role="status">
              <span>
                <strong>Demo account.</strong> Sample data you can look around; nothing can be changed.
              </span>
              <button type="button" className="secondary" onClick={onLogout} disabled={loggingOut}>
                Leave the demo
              </button>
            </div>
          )}
          {flash && (
            <div className="flash" role="status">
              <span>{flash}</span>
              <button type="button" className="secondary" onClick={onDismissFlash}>
                OK
              </button>
            </div>
          )}
          {/* The key remounts the page after a pull, which loads it again from the server, and
              restarts the short entry animation on every new page. */}
          <div className="page-enter" key={`${pathname}#${refreshCount}`}>
            <Suspense fallback={<PageSkeleton />}>
              <Outlet />
            </Suspense>
          </div>
        </main>
      </div>

      <nav className="tabbar" aria-label="Main">
        <NavLink to="/" end>
          <HomeIcon size={22} />
          Home
        </NavLink>
        <NavLink to="/expenses">
          <ReceiptIcon size={22} />
          Expenses
        </NavLink>
        <NavLink to="/add" className="tab-add" aria-label="Add expense">
          <span className="tab-add-circle">
            <PlusIcon size={24} />
          </span>
        </NavLink>
        <NavLink to="/reports">
          <ChartIcon size={22} />
          Reports
        </NavLink>
        <NavLink to="/more" className={inMoreSection ? 'active' : ''}>
          <MoreIcon size={22} />
          More
        </NavLink>
      </nav>
    </div>
  )
}
