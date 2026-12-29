import { Suspense, useEffect, useState } from 'react'
import { Navigate, Route, Routes, useLocation, useNavigate } from 'react-router'
import { getMe, logout, onLoggedOut, refreshSession, waitForServer, type Me } from './api'
import { formatDate } from './dates'
import AppShell from './AppShell'
import WakingUp from './components/WakingUp'
import { BrandLockup } from './components/icons'
import AuthForm from './AuthForm'
import AddExpense from './pages/AddExpense'
import Dashboard from './pages/Dashboard'
import Expenses from './pages/Expenses'
import More from './pages/More'

import Legal, { LegalLinks } from './pages/Legal'
import { isLegalPath } from './legal'
import ResetPassword from './pages/ResetPassword'
import { lazyPage } from './lazyPage'
import PageSkeleton from './components/PageSkeleton'

// Opened less often: loaded on first visit (and preloaded once the app is up).
const Categories = lazyPage(() => import('./pages/Categories'))
const Budgets = lazyPage(() => import('./pages/Budgets'))
const Goals = lazyPage(() => import('./pages/Goals'))
const Onboarding = lazyPage(() => import('./pages/Onboarding'))
const Recurring = lazyPage(() => import('./pages/Recurring'))
const Subscriptions = lazyPage(() => import('./pages/Subscriptions'))
const ImportCsv = lazyPage(() => import('./pages/ImportCsv'))
const Friends = lazyPage(() => import('./pages/Friends'))
const NetWorth = lazyPage(() => import('./pages/NetWorth'))
const Reports = lazyPage(() => import('./pages/Reports'))
const Settings = lazyPage(() => import('./pages/Settings'))
import AppBanner from './components/AppBanner'
import { setMonitoredUser } from './monitoring'

type Phase = 'waking' | 'offline' | 'serverError' | 'form' | 'ready'

export default function App() {
  const { pathname } = useLocation()
  const navigate = useNavigate()
  const [phase, setPhase] = useState<Phase>('waking')
  const [me, setMe] = useState<Me | null>(null)
  const [loggingOut, setLoggingOut] = useState(false)
  // Incrementing this restarts the startup sequence (used by the Retry button).
  const [attempt, setAttempt] = useState(0)
  // One-off messages: above the login form after asking for deletion, and on the first page
  // after a login that cancelled one.
  const [loginNotice, setLoginNotice] = useState<string | null>(null)
  const [flash, setFlash] = useState<string | null>(null)

  // Startup: wait for the server, then try to restore the session once.
  useEffect(() => {
    const controller = new AbortController()

    async function start() {
      // Offline: say so straight away instead of polling a server we cannot reach for 3 minutes.
      if (!navigator.onLine) {
        setPhase('offline')
        return
      }
      const server = await waitForServer(controller.signal)
      if (controller.signal.aborted) return
      if (server !== 'up') {
        setPhase(server === 'offline' ? 'offline' : 'serverError')
        return
      }

      const session = await refreshSession()
      if (controller.signal.aborted) return
      if (session === 'unreachable') {
        // The server answered the ping but not the refresh: offer Try again instead of the login form.
        setPhase('serverError')
        return
      }
      if (session === 'ok') {
        try {
          const user = await getMe()
          if (controller.signal.aborted) return
          setMe(user)
          setPhase('ready')
          return
        } catch {
          // Fall through to the login form.
        }
      }
      if (!controller.signal.aborted) setPhase('form')
    }

    start()

    // Cleanup: stops the ping polling and its timers.
    return () => controller.abort()
  }, [attempt])

  // Error reports carry the user's id (never the email), so repeated crashes can be grouped.
  useEffect(() => setMonitoredUser(me?.id ?? null), [me])

  // Return to the form if a session refresh ever fails.
  useEffect(
    () =>
      onLoggedOut(() => {
        setMe(null)
        setPhase('form')
      }),
    [],
  )

  // Coming back online from the offline screen starts over by itself.
  useEffect(() => {
    if (phase !== 'offline') return
    const onOnline = () => retry()
    window.addEventListener('online', onOnline)
    return () => window.removeEventListener('online', onOnline)
  }, [phase])

  function retry() {
    setPhase('waking')
    setAttempt((n) => n + 1)
  }

  async function loadUser() {
    const user = await getMe()
    setMe(user)
    setPhase('ready')
  }

  async function finishReset() {
    if (me) {
      await logout()
      setMe(null)
    }
    setPhase('form')
    navigate('/', { replace: true })
  }

  // The server has already ended every session; this ends the one in this browser too.
  async function handleAccountDeleted(deleteAfter: string) {
    await logout()
    setMe(null)
    setLoginNotice(
      `Your account and all its data will be deleted on ${formatDate(deleteAfter.slice(0, 10))}. ` +
        'Log in before then if you change your mind.',
    )
    setPhase('form')
    navigate('/', { replace: true })
  }

  // Everything on the server is gone (the save cleared the cached answers), so setup starts again.
  async function handleDataReset() {
    await loadUser()
    navigate('/onboarding', { replace: true })
  }

  async function handleLogout() {
    setLoggingOut(true)
    await logout()
    setLoggingOut(false)
    setMe(null)
    setPhase('form')
  }

  // Privacy, Terms, Delete your account and Contact open for anyone, signed in or not, even while
  // the server is asleep: they need nothing from it.
  if (isLegalPath(pathname)) return <Legal path={pathname} />

  // The reset link works whether or not someone is logged in on this device. The reset logs out
  // every session on the server, so it always ends on the login form.
  if (pathname === '/reset-password' && (phase === 'form' || phase === 'ready')) {
    return (
      <main className="welcome">
        <BrandLockup />
        <div className="card">
          <ResetPassword onDone={finishReset} />
        </div>
      </main>
    )
  }

  // The free server is starting: a full-screen page with a look at the app while it wakes.
  if (phase === 'waking') return <WakingUp />

  if (phase !== 'ready' || !me) {
    return (
      <main className="welcome">
        <BrandLockup />
        <AppBanner />
        <p className="tagline">
          Split every pay cycle 50/30/20 into needs, wants and savings, and see where your salary goes.
        </p>

        {phase === 'offline' && (
          <div className="card stack" role="status">
            <p>
              <strong>You&apos;re offline.</strong>
            </p>
            <p className="muted">
              Fifty30 needs a connection to load your budget. It continues by itself when you are back online.
            </p>
            <button onClick={retry}>Try again</button>
          </div>
        )}

        {phase === 'serverError' && (
          <div className="card stack">
            <p className="error" role="alert">
              Could not reach the server. Check your connection and try again.
            </p>
            <button onClick={retry}>Try again</button>
          </div>
        )}

        {phase === 'form' && (
          <div className="card">
            <AuthForm
              notice={loginNotice}
              onAuthenticated={async (restored) => {
                await loadUser()
                setLoginNotice(null)
                if (restored) setFlash('Welcome back. Your account will not be deleted.')
              }}
            />
          </div>
        )}
        <LegalLinks />
      </main>
    )
  }

  // Until onboarding is done, every URL shows the onboarding screen.
  if (me.payDay === null) {
    return (
      <Suspense fallback={<PageSkeleton />}>
        <Routes>
          <Route path="/onboarding" element={<Onboarding onDone={loadUser} />} />
          <Route path="*" element={<Navigate to="/onboarding" replace />} />
        </Routes>
      </Suspense>
    )
  }

  return (
    <Routes>
      <Route
        element={
          <AppShell
            email={me.email}
            demo={me.demo}
            onLogout={handleLogout}
            loggingOut={loggingOut}
            flash={flash}
            onDismissFlash={() => setFlash(null)}
          />
        }
      >
        <Route index element={<Dashboard me={me} />} />
        <Route path="add" element={<AddExpense />} />
        <Route path="expenses" element={<Expenses />} />
        <Route path="budgets" element={<Budgets />} />
        <Route path="goals" element={<Goals />} />
        <Route path="more" element={<More me={me} onLogout={handleLogout} loggingOut={loggingOut} />} />
        <Route path="categories" element={<Categories />} />
        <Route path="reports" element={<Reports openingBalancePaise={me.openingBalancePaise} />} />
        <Route path="recurring" element={<Recurring />} />
        <Route path="subscriptions" element={<Subscriptions />} />
        <Route path="import" element={<ImportCsv />} />
        <Route path="friends" element={<Friends />} />
        <Route path="net-worth" element={<NetWorth />} />
        <Route
          path="settings"
          element={
            <Settings
              me={me}
              onUserChanged={loadUser}
              onAccountDeleted={handleAccountDeleted}
              onDataReset={handleDataReset}
            />
          }
        />
      </Route>
      <Route path="*" element={<Navigate to="/" replace />} />
    </Routes>
  )
}
