import { Component, lazy, Suspense, useEffect, useState } from 'react'
import Icon from './components/Icon'
import type { IconName } from './components/Icon'
import type { FormEvent, ReactNode } from 'react'
import { Card, Field, Loading, Notice } from './components/ui'
import { matchRoute, navigate, usePath } from './lib/router'
import { SessionProvider, useSession } from './lib/session'
import type { Role } from './lib/types'
const Dashboard = lazy(() => import('./pages/Dashboard'))
const Settings = lazy(() => import('./pages/Settings'))
const Groups = lazy(() => import('./pages/Groups'))
const NewEnrollment = lazy(() => import('./pages/NewEnrollment'))
const Finance = lazy(() => import('./pages/Finance'))
const Cases = lazy(() => import('./pages/Cases'))
const Exceptions = lazy(() => import('./pages/Exceptions'))
const RegisterPayment = lazy(() => import('./pages/RegisterPayment'))
const TeacherHome = lazy(() => import('./pages/TeacherHome'))
const Transfers = lazy(() => import('./pages/Transfers'))
const SessionList = lazy(() => import('./pages/Attendance').then((m) => ({ default: m.SessionList })))
const SessionAttendance = lazy(() => import('./pages/Attendance').then((m) => ({ default: m.SessionAttendance })))
const StudentList = lazy(() => import('./pages/Students').then((m) => ({ default: m.StudentList })))
const StudentFile = lazy(() => import('./pages/Students').then((m) => ({ default: m.StudentFile })))

interface RouteDef {
  path: string
  roles: Role[]
  nav?: string
  icon?: IconName
  section?: string
  render: (p: Record<string, string>) => ReactNode
}

/**
 * Mapa de pantallas por rol (F00). La interfaz solo oculta lo que el rol no usa;
 * la autorización real la aplican las políticas RLS y las RPC en Supabase.
 * C02 y C04 se ofrecen solo a secretaría por decisión de diseño (el backend permite también a dirección).
 */
const ROUTES: RouteDef[] = [
  { path: '/tablero', roles: ['admin', 'cashier'], nav: 'Inicio', icon: 'home', section: 'Día a día', render: () => <Dashboard /> },
  { path: '/mis-grupos', roles: ['teacher'], nav: 'Mis grupos', icon: 'groups', section: 'Día a día', render: () => <TeacherHome /> },
  { path: '/alumnos', roles: ['admin', 'cashier'], nav: 'Alumnos', icon: 'students', section: 'Día a día', render: () => <StudentList /> },
  { path: '/matricula/nueva', roles: ['cashier'], nav: 'Nueva matrícula', icon: 'book', section: 'Día a día', render: () => <NewEnrollment /> },
  { path: '/pagos/registrar', roles: ['cashier'], nav: 'Registrar pago', icon: 'payment', section: 'Día a día', render: () => <RegisterPayment /> },
  { path: '/finanzas', roles: ['admin'], nav: 'Finanzas', icon: 'payment', section: 'Día a día', render: () => <Finance /> },
  { path: '/casos', roles: ['admin', 'cashier'], nav: 'Seguimiento', icon: 'followup', section: 'Día a día', render: () => <Cases /> },
  { path: '/asistencia', roles: ['teacher'], nav: 'Asistencia', icon: 'calendar', section: 'Día a día', render: () => <SessionList /> },
  { path: '/grupos', roles: ['admin'], nav: 'Grupos', icon: 'groups', section: 'Organización', render: () => <Groups /> },
  { path: '/excepciones', roles: ['admin'], nav: 'Autorizaciones', icon: 'shield', section: 'Organización', render: () => <Exceptions /> },
  { path: '/traslados', roles: ['admin'], nav: 'Traslados', icon: 'transfer', section: 'Organización', render: () => <Transfers /> },
  { path: '/configuracion', roles: ['admin', 'cashier', 'teacher'], nav: 'Configuración', icon: 'settings', render: () => <Settings /> },
  { path: '/ciclos', roles: ['admin'], render: () => <Settings /> },
  { path: '/alumnos/:id', roles: ['admin', 'cashier'], render: (p) => <StudentFile studentId={p.id} /> },
  { path: '/asistencia/:id', roles: ['teacher'], render: (p) => <SessionAttendance sessionId={p.id} /> },
]

const HOME: Record<Role, string> = { admin: '/tablero', cashier: '/tablero', teacher: '/mis-grupos' }
const ROLE_LABEL: Record<Role, string> = { admin: 'Dirección', cashier: 'Secretaría', teacher: 'Docente' }

class PageBoundary extends Component<{ children: ReactNode; route: string }, { failed: boolean }> {
  state = { failed: false }
  static getDerivedStateFromError() { return { failed: true } }
  componentDidUpdate(previous: { route: string }) { if (this.state.failed && previous.route !== this.props.route) this.setState({ failed: false }) }
  render() {
    if (this.state.failed) return <Card title="No pudimos abrir esta página"><p>Actualiza para volver a cargarla. Los datos que ya guardaste se conservan.</p><button className="btn btn-primary" onClick={() => window.location.reload()}>Actualizar página</button></Card>
    return this.props.children
  }
}

function Login() {
  const { signIn } = useSession()
  const [email, setEmail] = useState('')
  const [password, setPassword] = useState('')
  const [error, setError] = useState('')
  const [busy, setBusy] = useState(false)

  async function submit(e: FormEvent) {
    e.preventDefault()
    if (busy) return
    setBusy(true)
    setError('')
    const message = await signIn(email, password)
    if (message) setError(message)
    setBusy(false)
  }

  return (
    <main className="auth">
      <section className="auth-story" aria-label="Gestión académica">
        <div className="auth-wordmark"><span className="brand-mark">a.</span><span>Academia</span></div>
        <div className="auth-story-copy"><span className="eyebrow">TODO EN SU LUGAR</span><h1>Más cerca de tus alumnos.<br /><em>Al día con tu academia.</em></h1><p>Matrículas, pagos y asistencia para acompañar a cada estudiante desde el primer día.</p></div>
        <div className="auth-bottom"><span>Gestión académica</span><span>Hecho para el trabajo de cada día.</span></div>
      </section>
      <section className="auth-form-area">
        <form className="auth-card" onSubmit={submit} noValidate>
          <div className="mobile-auth-brand"><span className="brand-mark">a.</span>Academia</div>
          <span className="eyebrow">BIENVENIDO DE NUEVO</span><h2>Ingresa a tu cuenta</h2><p className="auth-intro">Usa el correo que tu academia te asignó.</p>
          <Field label="Correo electrónico"><input type="email" autoComplete="username" placeholder="nombre@academia.com" value={email} onChange={(e) => setEmail(e.target.value)} /></Field>
          <Field label="Contraseña"><input type="password" autoComplete="current-password" value={password} onChange={(e) => setPassword(e.target.value)} /></Field>
          {error && <Notice tone="error">{error}</Notice>}
          <button type="submit" className="btn btn-primary auth-submit" disabled={busy || !email || !password}>{busy ? 'Ingresando…' : 'Iniciar sesión'}<Icon name="arrow" size={18} /></button>
          <p className="auth-help">¿Necesitas acceso? Consulta con la dirección de tu academia.</p>
        </form>
      </section>
    </main>
  )
}

function Screen({ title, children }: { title: string; children?: ReactNode }) {
  return (
    <main className="system-screen">
      <div className="card auth-card">
        <h1>{title}</h1>
        {children}
      </div>
    </main>
  )
}

function Shell() {
  const session = useSession()
  const path = usePath()
  const [menuOpen, setMenuOpen] = useState(false)
  useEffect(() => { setMenuOpen(false); window.scrollTo({ top: 0 }) }, [path])
  useEffect(() => { const close = (e: KeyboardEvent) => { if (e.key === 'Escape') setMenuOpen(false) }; window.addEventListener('keydown', close); return () => window.removeEventListener('keydown', close) }, [])
  useEffect(() => {
    if (!menuOpen) return
    const previous = document.activeElement as HTMLElement | null
    const links = Array.from(document.querySelectorAll<HTMLElement>('#menu-principal a, #menu-principal button'))
    links[0]?.focus()
    const trap = (event: KeyboardEvent) => {
      if (event.key !== 'Tab' || links.length === 0) return
      if (event.shiftKey && document.activeElement === links[0]) { event.preventDefault(); links[links.length - 1].focus() }
      else if (!event.shiftKey && document.activeElement === links[links.length - 1]) { event.preventDefault(); links[0].focus() }
    }
    window.addEventListener('keydown', trap)
    return () => { window.removeEventListener('keydown', trap); previous?.focus() }
  }, [menuOpen])

  if (session.status === 'unconfigured')
    return (
      <Screen title="Falta la configuración">
        <Notice tone="warn">
          La academia aún no tiene el servicio configurado. Contacta con la persona encargada.
        </Notice>
      </Screen>
    )
  if (session.status === 'loading') return <Screen title="Cargando"><Loading label="Cargando sesión…" /></Screen>
  if (session.status === 'signedOut') return <Login />
  if (session.status === 'error')
    return (
      <Screen title="No pudimos cargar tu acceso">
        <Notice tone="error">{session.errorMessage}</Notice>
        <div className="actions">
          <button type="button" className="btn btn-primary" onClick={session.reload}>Reintentar</button>
          <button type="button" className="btn btn-ghost" onClick={session.signOut}>Cerrar sesión</button>
        </div>
      </Screen>
    )
  if (session.status === 'noAccess' || !session.access)
    return (
      <Screen title="Sin acceso">
        <Notice tone="warn">Tu cuenta no pertenece a ninguna academia. Pide a dirección que te dé acceso.</Notice>
        <button type="button" className="btn btn-ghost" onClick={session.signOut}>Cerrar sesión</button>
      </Screen>
    )

  const { access } = session
  const role = access.role
  const mine = ROUTES.filter((r) => r.roles.includes(role))

  let content: ReactNode = null
  let known = false
  for (const r of ROUTES) {
    const params = matchRoute(r.path, path)
    if (!params) continue
    known = true
    content = r.roles.includes(role) ? r.render(params) : null
    break
  }
  if (path === '/' || path === '') {
    navigate(HOME[role])
    return null
  }

  const active = (target: string) => path === target || path.startsWith(target + '/') || (target === '/configuracion' && path === '/ciclos')
  const current = ROUTES.find((route) => matchRoute(route.path, path))
  const navLink = (route: RouteDef) => <a key={route.path} href={`#${route.path}`} className={active(route.path) ? 'is-active' : ''} aria-current={active(route.path) ? 'page' : undefined}><Icon name={route.icon ?? 'home'} size={19} /><span>{route.nav}</span></a>
  const initials = access.academy_name.split(' ').filter((word) => word.toLowerCase() !== 'academia').slice(0,2).map((word) => word[0]).join('') || 'A'
  return (
    <div className="shell">
      <a className="skip-link" href="#contenido">Ir al contenido</a>
      {menuOpen && <button className="nav-backdrop" aria-label="Cerrar menú" onClick={() => setMenuOpen(false)} />}
      <aside className={`sidebar${menuOpen ? ' is-open' : ''}`} id="menu-principal">
        <a className="sidebar-brand" href={`#${HOME[role]}`} aria-label="Inicio de Academia"><span className="brand-mark">a.</span><span>Academia<span className="brand-caption">GESTIÓN ACADÉMICA</span></span></a>
        <div className="academy-switch"><span className="academy-monogram">{initials}</span><div><strong>{access.academy_name}</strong><span>{ROLE_LABEL[role]}</span></div></div>
        <nav className="sidenav" aria-label="Principal">
          {['Día a día', 'Organización'].map((section) => { const links = mine.filter((route) => route.nav && route.section === section); return links.length > 0 && <div className="nav-section" key={section}><span className="nav-section-label">{section}</span>{links.map(navLink)}</div> })}
          <div className="nav-bottom">{mine.filter((route) => route.path === '/configuracion').map(navLink)}<button className="nav-logout" onClick={session.signOut}><Icon name="logout" size={19} /><span>Cerrar sesión</span></button></div>
        </nav>
      </aside>
      <div className="main-area">
        <header className="topbar">
          <div className="topbar-location"><button className="menu-toggle" aria-label={menuOpen ? 'Cerrar menú' : 'Abrir menú'} aria-expanded={menuOpen} aria-controls="menu-principal" onClick={() => setMenuOpen(!menuOpen)}><Icon name={menuOpen ? 'close' : 'menu'} /></button><span className="topbar-academy">{access.academy_name}</span><span className="breadcrumb-divider">/</span><span>{current?.nav ?? (path.startsWith('/alumnos/') ? 'Ficha del alumno' : 'Asistencia')}</span></div>
          <a className="account-link" href="#/configuracion?tab=cuenta"><div className="account-text"><strong>{ROLE_LABEL[role]}</strong><span>Mi cuenta</span></div><span className="user-avatar">{ROLE_LABEL[role].slice(0,2).toUpperCase()}</span></a>
        </header>
        <main className="content" id="contenido">
          <PageBoundary route={path}><Suspense fallback={<Loading label="Cargando página…" />}>
            {content ?? <Card title={known ? 'Sin permiso' : 'Página no encontrada'}><p>{known ? 'Tu perfil no tiene acceso a esta sección.' : 'La página que buscas no está disponible.'}</p><button className="btn btn-primary" onClick={() => navigate(HOME[role])}>Volver al inicio</button></Card>}
          </Suspense></PageBoundary>
        </main>
        <footer className="app-footer"><span>{access.academy_name}</span><span>Gestión académica</span></footer>
      </div>
    </div>
  )
}

export default function App() {
  return (
    <SessionProvider>
      <Shell />
    </SessionProvider>
  )
}
