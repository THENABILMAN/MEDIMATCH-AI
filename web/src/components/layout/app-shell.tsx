import { Phone, SignOut } from '@phosphor-icons/react'
import { useEffect, useState } from 'react'
import { useTranslation } from 'react-i18next'
import { Link, NavLink, Outlet, useLocation, useNavigate } from 'react-router-dom'
import { useDeskUnread, useUnreadRecords } from '../../api/hooks'
import { useWaitingOrders } from '../../api/pharmacy-hooks'
import { useAuth } from '../../contexts/AuthContext'
import { EMERGENCY_NUMBER } from '../../lib/constants'
import { cn } from '../../lib/cn'
import type { UserRole } from '../../types'
import { ErrorBoundary } from '../common/ErrorBoundary'
import { Banner } from '../ui/banner'
import { Button } from '../ui/button'
import { Cloth, motif } from '../ui/embroidery'
import { IconButton } from '../ui/icon-button'
import { Sheet } from '../ui/sheet'
import { LanguageSwitch } from './language-switch'
import { Logo } from './logo'

interface NavItem {
  to: string
  label: string
}

const NAV: Record<UserRole | 'public', NavItem[]> = {
  public: [{ to: '/doctors', label: 'nav.findDoctors' }],
  patient: [
    { to: '/chat', label: 'nav.assistant' },
    { to: '/doctors', label: 'nav.findDoctors' },
    { to: '/appointments', label: 'nav.appointments' },
    { to: '/records', label: 'nav.records' },
    { to: '/medicines', label: 'nav.medicines' },
    { to: '/messages', label: 'nav.messages' },
    { to: '/account', label: 'nav.account' },
  ],
  assistant: [
    { to: '/assistant', label: 'nav.today' },
    { to: '/assistant/days', label: 'nav.comingDays' },
    { to: '/assistant/messages', label: 'nav.messages' },
    { to: '/account', label: 'nav.account' },
  ],
  pharmacy: [
    { to: '/pharmacy', label: 'nav.orders' },
    { to: '/pharmacy/medicines', label: 'nav.medicines' },
    { to: '/pharmacy/settings', label: 'nav.pharmacy' },
    { to: '/account', label: 'nav.account' },
  ],
  doctor: [
    { to: '/doctor/appointments', label: 'nav.appointments' },
    { to: '/doctor/patients', label: 'nav.patients' },
    { to: '/doctor/messages', label: 'nav.messages' },
    { to: '/doctor/availability', label: 'nav.availability' },
    { to: '/doctor/profile', label: 'nav.profile' },
    { to: '/doctor/credentials', label: 'nav.credentials' },
    { to: '/doctor/verification', label: 'nav.verification' },
    { to: '/doctor/billing', label: 'nav.billing' },
    { to: '/doctor/assistants', label: 'nav.assistants' },
  ],
  admin: [
    { to: '/admin/queue', label: 'nav.queue' },
    { to: '/admin/payments', label: 'nav.payments' },
    { to: '/admin/doctors', label: 'nav.doctors' },
    { to: '/admin/patients', label: 'nav.patients' },
    { to: '/admin/billing', label: 'nav.billing' },
    { to: '/admin/pharmacies', label: 'nav.pharmacies' },
    { to: '/admin/specialties', label: 'nav.specialties' },
    { to: '/admin/audit-logs', label: 'nav.auditLog' },
  ],
}

const ON_CLOTH = 'text-white hover:bg-primary-hover active:bg-primary-pressed'

function barLink(onCloth: boolean) {
  return ({ isActive }: { isActive: boolean }) =>
    cn(
      'body-2 flex min-h-10 items-center rounded-xl px-2 py-2 whitespace-nowrap transition-colors min-[1440px]:px-3',
      onCloth ? ON_CLOTH : isActive ? 'bg-primary text-white' : 'text-muted hover:bg-canvas hover:text-ink'
    )
}

const CLOTH_ENDS = 48

/** The bar floats over the stitched hero until the page starts to move. */
function useOverCloth(isHome: boolean) {
  const [atTop, setAtTop] = useState(() => window.scrollY < CLOTH_ENDS)
  useEffect(() => {
    if (!isHome) return
    const update = () => setAtTop(window.scrollY < CLOTH_ENDS)
    update()
    window.addEventListener('scroll', update, { passive: true })
    return () => window.removeEventListener('scroll', update)
  }, [isHome])
  return isHome && atTop
}

function railLink({ isActive }: { isActive: boolean }) {
  return cn(
    'flex min-h-9 items-center rounded-xl px-3 transition-colors',
    isActive ? 'body-5 bg-white text-primary' : 'body-6 text-white hover:bg-primary-hover'
  )
}

function menuLink({ isActive }: { isActive: boolean }) {
  return cn(
    'heading-4 flex min-h-12 items-center rounded-lg transition-colors',
    isActive ? 'text-ink underline underline-offset-8' : 'text-muted hover:text-ink'
  )
}

/** Two lines that turn into a cross. */
function MenuGlyph({ open }: { open: boolean }) {
  const line = 'absolute inset-x-0 h-0.5 rounded-full bg-current transition-transform duration-500'
  return (
    <span aria-hidden className="relative block h-3 w-6">
      <span className={cn(line, 'top-0', open && 'translate-y-[5px] rotate-45')} />
      <span className={cn(line, 'bottom-0', open && '-translate-y-[5px] -rotate-45')} />
    </span>
  )
}

/** Starts as the lines of the menu button, then turns as the panel opens. */
function ClosingGlyph() {
  const [open, setOpen] = useState(false)
  useEffect(() => {
    const frame = requestAnimationFrame(() => setOpen(true))
    return () => cancelAnimationFrame(frame)
  }, [])
  return <MenuGlyph open={open} />
}

const COUNT_LABELS: Record<string, string> = { '/records': 'records.unreadCount', '/pharmacy': 'pharmacy.waitingCount' }

/** Pages that are the start of another page's address, so only an exact match is the current one. */
const EXACT = new Set(['/assistant', '/pharmacy'])

/** A menu item's name, with how many new things wait behind it. */
function NavLabel({ item, counts }: { item: NavItem; counts: Record<string, number> }) {
  const { t } = useTranslation()
  const unread = counts[item.to] ?? 0
  if (unread === 0) return <>{t(item.label)}</>
  return (
    <>
      {t(item.label)}
      <span className="ml-1 inline-flex min-w-5 items-center justify-center rounded-full bg-danger px-1 caption-4 text-white tabular">
        <span aria-hidden>{unread}</span>
        <span className="sr-only">{t(COUNT_LABELS[item.to] ?? 'desk.unreadCount', { count: unread })}</span>
      </span>
    </>
  )
}

const LINK_STEP_MS = 60
const LINK_SEQUENCE_MS = 400

function EmergencyLink() {
  const { t } = useTranslation()
  return (
    <a
      href={`tel:${EMERGENCY_NUMBER}`}
      className="body-5 inline-flex min-h-10 items-center gap-1 rounded-xl bg-danger px-3 whitespace-nowrap text-white transition-[background-color,transform] hover:bg-danger-pressed active:scale-[0.98]"
    >
      <Phone aria-hidden className="size-4" />
      {t('nav.emergency', { number: EMERGENCY_NUMBER })}
    </a>
  )
}

function SiteFooter() {
  const { t } = useTranslation()
  const links = [
    { to: '/doctors', label: 'nav.findDoctors' },
    { to: '/for-doctors', label: 'home.forDoctors' },
    { to: '/privacy', label: 'legal.privacy.link' },
    { to: '/terms', label: 'legal.terms.link' },
  ]
  return (
    <footer className="bg-primary-pressed text-white print:hidden">
      <div className="home-gutter flex flex-col gap-4 py-8 md:flex-row md:items-center md:justify-between">
        <div className="flex flex-col items-start gap-3">
          <Logo onCloth />
          <p className="body-6 max-w-[56ch]">{t('home.footer')}</p>
        </div>
        <nav aria-label={t('nav.footer')} className="flex flex-wrap gap-x-4 gap-y-2">
          {links.map((item) => (
            <Link key={item.to} to={item.to} className="body-5 whitespace-nowrap underline underline-offset-4">
              {t(item.label)}
            </Link>
          ))}
        </nav>
      </div>
    </footer>
  )
}

export function AppShell() {
  const { t } = useTranslation()
  const { user, role, logout, notice, clearNotice } = useAuth()
  const navigate = useNavigate()
  const { pathname } = useLocation()
  const [menuOpen, setMenuOpen] = useState(false)

  const items = NAV[role ?? 'public']
  const unreadRecords = useUnreadRecords(role === 'patient').data?.unread ?? 0
  const unreadChats = useDeskUnread(role === 'patient').data?.unread ?? 0
  const waitingOrders = useWaitingOrders(role === 'pharmacy').data?.waiting ?? 0
  const counts = { '/records': unreadRecords, '/messages': unreadChats, '/pharmacy': waitingOrders }
  const showEmergency = !role || role === 'patient'
  const isAdmin = role === 'admin'
  // A long menu needs a wider screen before it fits on one line
  const wide = items.length > 5
  const onBar = wide ? 'hidden xl:flex' : 'hidden lg:flex'
  const isHome = pathname === '/'
  const onCloth = useOverCloth(isHome)
  const showFooter = !isAdmin && !pathname.startsWith('/chat')
  const linkDelay = Math.min(LINK_STEP_MS, LINK_SEQUENCE_MS / Math.max(items.length, 1))

  async function signOut() {
    setMenuOpen(false)
    navigate('/')
    await logout()
  }

  return (
    <div className={cn('min-h-dvh', isAdmin ? 'lg:grid lg:grid-cols-[216px_minmax(0,1fr)]' : 'flex flex-col')}>
      <a
        href="#main"
        className="fixed top-2 left-2 z-50 -translate-y-20 rounded-lg bg-primary px-4 py-2 text-white focus:translate-y-0"
      >
        {t('nav.skipToContent')}
      </a>

      {isAdmin && (
        <Cloth className="sticky top-0 hidden h-dvh lg:block">
          <aside className="flex h-full flex-col gap-4 p-3">
            <div className="px-3 pt-2" {...motif({ kind: 'quiet' })}>
              <Logo onCloth />
            </div>
            <nav aria-label={t('nav.main')} className="flex flex-col gap-0.5" {...motif({ kind: 'quiet' })}>
              {items.map((item) => (
                <NavLink key={item.to} to={item.to} end={EXACT.has(item.to)} className={railLink}>
                  <NavLabel item={item} counts={counts} />
                </NavLink>
              ))}
            </nav>
            <div className="flex min-h-0 flex-1 items-center justify-center">
              <div className="hidden size-28 [@media(min-height:760px)]:block" {...motif({ kind: 'lotus', done: 8 })} />
            </div>
            <div className="flex flex-col items-start gap-1" {...motif({ kind: 'quiet' })}>
              <LanguageSwitch className={ON_CLOTH} />
              <Button variant="ghost" size="sm" className={ON_CLOTH} onClick={() => void signOut()}>
                <SignOut aria-hidden className="size-4" />
                {t('nav.signOut')}
              </Button>
            </div>
          </aside>
        </Cloth>
      )}

      <div className="flex min-h-dvh min-w-0 flex-col">
        <header
          className={cn(
            'pointer-events-none sticky top-0 z-30 flex justify-center px-4 py-3 print:hidden',
            isAdmin && 'lg:hidden'
          )}
        >
          <div
            className={cn(
              'pointer-events-auto flex h-14 w-full max-w-[1376px] items-center justify-between gap-4 rounded-2xl border px-3 transition-colors md:px-4',
              onCloth ? 'border-transparent text-white' : 'border-border bg-surface/90 backdrop-blur-md'
            )}
          >
            <div className="flex min-w-0 items-center gap-4">
              <Logo compact={showEmergency} onCloth={onCloth} />
              <nav aria-label={t('nav.main')} className={cn('items-center gap-1', onBar)}>
                {items.map((item) => (
                  <NavLink key={item.to} to={item.to} end={EXACT.has(item.to)} className={barLink(onCloth)}>
                    <NavLabel item={item} counts={counts} />
                  </NavLink>
                ))}
              </nav>
            </div>

            <div className="flex items-center gap-2">
              {showEmergency && <EmergencyLink />}
              <div className={cn('items-center gap-1', onBar)}>
                <LanguageSwitch className={cn(onCloth && ON_CLOTH)} />
                {user ? (
                  <Button variant="ghost" size="sm" className={cn(onCloth && ON_CLOTH)} onClick={() => void signOut()}>
                    {t('nav.signOut')}
                  </Button>
                ) : (
                  <>
                    <Button asChild variant="ghost" size="sm" className={cn(onCloth && ON_CLOTH)}>
                      <NavLink to="/login">{t('nav.signIn')}</NavLink>
                    </Button>
                    {/* The home page keeps one main action above the fold */}
                    {!isHome && (
                      <Button asChild size="sm">
                        <NavLink to="/register">{t('nav.createAccount')}</NavLink>
                      </Button>
                    )}
                  </>
                )}
              </div>
              <div className={wide ? 'xl:hidden' : 'lg:hidden'}>
                <IconButton
                  label={t('nav.openMenu')}
                  className={cn(onCloth && ON_CLOTH)}
                  onClick={() => setMenuOpen(true)}>
                  <MenuGlyph open={menuOpen} />
                </IconButton>
              </div>
            </div>
          </div>
        </header>

        <Sheet
          open={menuOpen}
          onOpenChange={setMenuOpen}
          title={t('nav.menu')}
          fullScreen
          closeIcon={<ClosingGlyph />}
          footer={
            user ? (
              <Button variant="secondary" className="w-full" onClick={() => void signOut()}>
                <SignOut aria-hidden className="size-4" />
                {t('nav.signOut')}
              </Button>
            ) : (
              <div className="flex flex-col gap-2">
                <Button asChild>
                  <NavLink to="/register" onClick={() => setMenuOpen(false)}>
                    {t('nav.createAccount')}
                  </NavLink>
                </Button>
                <Button asChild variant="secondary">
                  <NavLink to="/login" onClick={() => setMenuOpen(false)}>
                    {t('nav.signIn')}
                  </NavLink>
                </Button>
              </div>
            )
          }
        >
          <nav aria-label={t('nav.main')} className="flex flex-col gap-1">
            {items.map((item, index) => (
              <NavLink
                key={item.to}
                to={item.to}
                end={EXACT.has(item.to)}
                className={(state) => cn(menuLink(state), 'animate-link-in')}
                style={{ animationDelay: `${index * linkDelay}ms` }}
                onClick={() => setMenuOpen(false)}
              >
                <NavLabel item={item} counts={counts} />
              </NavLink>
            ))}
          </nav>
          <LanguageSwitch className="mt-4 -ml-3" />
        </Sheet>

        <main id="main" tabIndex={-1} className={cn('flex flex-1 flex-col outline-none', isHome && '-mt-20')}>
          <ErrorBoundary>
            {notice && (
              <div className="page-gutter pt-4">
                <Banner
                  tone="warning"
                  action={
                    <Button variant="ghost" size="sm" onClick={clearNotice}>
                      {t('common.close')}
                    </Button>
                  }
                >
                  {notice}
                </Banner>
              </div>
            )}
            <Outlet />
          </ErrorBoundary>
        </main>

        {showFooter && <SiteFooter />}
      </div>
    </div>
  )
}
