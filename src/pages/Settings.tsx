import { Suspense, lazy, useEffect, useState } from 'react'
import { Card, ErrorBanner, Field, Loading, Notice, Page, useAsync } from '../components/ui'
import { useSession } from '../lib/session'
import { supabase } from '../lib/supabase'
import { asAppError } from '../lib/errors'
import type { AppError } from '../lib/errors'
import { readQuery } from '../lib/router'
const Cycles = lazy(() => import('./Cycles'))

export default function Settings() {
  const { access, email, signOut } = useSession()
  const [tab, setTab] = useState(readQuery().get('tab') === 'cuenta' || access?.role !== 'admin' ? 'cuenta' : 'ciclos')
  useEffect(() => {
    const changed = () => { if (readQuery().get('tab') === 'cuenta') setTab('cuenta') }
    window.addEventListener('hashchange', changed)
    return () => window.removeEventListener('hashchange', changed)
  }, [])
  const [name, setName] = useState<string | null>(null)
  const [busy, setBusy] = useState(false)
  const [saved, setSaved] = useState(false)
  const [error, setError] = useState<AppError | null>(null)
  const profile = useAsync(async () => {
    const { data: auth, error: authError } = await supabase.auth.getUser()
    if (authError || !auth.user) throw authError ?? new Error('No se pudo cargar tu cuenta.')
    const { data, error } = await supabase.from('profiles').select('id, full_name').eq('id', auth.user.id).single()
    if (error) throw error
    return data as { id: string; full_name: string }
  }, [])
  async function save() {
    const fullName = (name ?? profile.data?.full_name ?? '').trim()
    if (!fullName || !profile.data || busy) return
    setBusy(true); setSaved(false); setError(null)
    const { error } = await supabase.from('profiles').update({ full_name: fullName }).eq('id', profile.data.id)
    if (error) setError(asAppError(error))
    else { setSaved(true); profile.reload() }
    setBusy(false)
  }
  return (
    <Page title="Configuración" subtitle="Tu cuenta y la organización de los periodos académicos.">
      <div className="section-tabs" role="tablist" aria-label="Configuración">
        {access?.role === 'admin' && <button role="tab" aria-selected={tab === 'ciclos'} onClick={() => setTab('ciclos')}>Ciclos académicos</button>}
        <button role="tab" aria-selected={tab === 'cuenta'} onClick={() => setTab('cuenta')}>Mi cuenta</button>
      </div>
      {tab === 'ciclos' && access?.role === 'admin' ? <Suspense fallback={<Loading />}><Cycles embedded /></Suspense> : (
        <div className="settings-account">
          <Card title="Datos de tu cuenta">
            {profile.loading && <Loading />}
            {profile.error && <ErrorBanner error={profile.error} onRetry={profile.reload} />}
            {error && <ErrorBanner error={error} />}
            {saved && <Notice tone="ok">Tu nombre se actualizó.</Notice>}
            <Field label="Nombre"><input value={name ?? profile.data?.full_name ?? ''} onChange={(event) => { setName(event.target.value); setSaved(false) }} autoComplete="name" maxLength={120} /></Field>
            <Field label="Correo de acceso"><input value={email} readOnly /></Field>
            <div className="account-detail"><span>Academia</span><strong>{access?.academy_name}</strong></div>
            <div className="account-detail"><span>Perfil</span><strong>{{ admin: 'Dirección', cashier: 'Secretaría', teacher: 'Docente' }[access?.role ?? 'teacher']}</strong></div>
            <p className="muted">Si necesitas cambiar tu correo o tus permisos, consulta a dirección.</p>
            <div className="actions"><button className="btn btn-primary" onClick={save} disabled={busy || !profile.data || !(name ?? profile.data.full_name).trim()}>{busy ? 'Guardando…' : 'Guardar cambios'}</button></div>
          </Card>
          <Card title="Sesión"><p className="muted">Cierra la sesión al terminar si utilizas un equipo compartido.</p><button className="btn btn-ghost" onClick={signOut}>Cerrar sesión</button></Card>
        </div>
      )}
    </Page>
  )
}
