import { useState } from 'react'
import { Badge, Card, Empty, ErrorBanner, Loading, Page, SeatBar, useAsync } from '../components/ui'
import CyclePicker from '../components/CyclePicker'
import Icon from '../components/Icon'
import { capacities, cycleCases, listCycles, listEnrollments, listGroups } from '../lib/api'
import { formatDate, money, SHIFT_LABEL } from '../lib/domain'
import { navigate } from '../lib/router'
import { useSession } from '../lib/session'
import { useSelectedCycle } from '../lib/useSelectedCycle'

export default function Dashboard() {
  const { access } = useSession()
  const cycles = useAsync(listCycles, [])
  const [cycleId, setCycleId] = useSelectedCycle(cycles.data)
  const [tab, setTab] = useState<'debt' | 'attendance'>('debt')
  const data = useAsync(async () => {
    if (!cycleId) return null
    const [cases, enrollments, groups] = await Promise.all([cycleCases(cycleId), listEnrollments(), listGroups()])
    const selectedGroups = groups.filter((group) => group.cycle_id === cycleId)
    return { cases, enrollments: enrollments.filter((enrollment) => enrollment.cycle_id === cycleId), groups: selectedGroups, caps: await capacities(selectedGroups) }
  }, [cycleId])
  const d = data.data
  const debt = (d?.cases ?? []).filter((entry) => entry.case_type === 'debt').sort((a,b) => (b.balance ?? 0) - (a.balance ?? 0))
  const absences = (d?.cases ?? []).filter((entry) => entry.case_type === 'attendance' && entry.status !== 'resolved').sort((a,b) => (b.absences ?? 0) - (a.absences ?? 0))
  const overdue = debt.reduce((sum, entry) => sum + (entry.balance ?? 0), 0)
  const active = (d?.enrollments ?? []).filter((entry) => ['active', 'exception'].includes(entry.status)).length
  const pending = (d?.enrollments ?? []).filter((entry) => entry.status === 'pending').length
  const exceptions = (d?.enrollments ?? []).filter((entry) => entry.status === 'exception').length
  const date = new Intl.DateTimeFormat('es-PE', { weekday: 'long', day: 'numeric', month: 'long', timeZone: 'America/Lima' }).format(new Date())
  return (
    <Page title="El día en tu academia" subtitle={date} actions={<button className="btn btn-primary" onClick={() => navigate(access?.role === 'cashier' ? '/matricula/nueva' : '/alumnos')}><Icon name={access?.role === 'cashier' ? 'book' : 'students'} size={17} />{access?.role === 'cashier' ? 'Nueva matrícula' : 'Ver alumnos'}</button>}>
      {cycles.error && <ErrorBanner error={cycles.error} onRetry={cycles.reload} />}
      {cycles.loading && <Loading />}
      {cycles.data?.length === 0 && <Empty>Aún no hay un periodo académico. Puedes crearlo en Configuración.</Empty>}
      {cycles.data && cycles.data.length > 0 && <CyclePicker cycles={cycles.data} value={cycleId} onChange={setCycleId} />}
      {data.error && <ErrorBanner error={data.error} onRetry={data.reload} />}
      {data.loading && cycleId && <Loading />}
      {d && !data.loading && <>
        <div className="overview-metrics">
          <button className="overview-metric" onClick={() => { setTab('debt'); document.getElementById('prioridades')?.scrollIntoView({ behavior: 'smooth', block: 'nearest' }) }}><span className="metric-top">Por cobrar <Icon name="payment" size={19} /></span><strong>{money(overdue)}</strong><span>{debt.length === 0 ? 'Sin pagos vencidos' : `${debt.length} ${debt.length === 1 ? 'alumno con pagos vencidos' : 'alumnos con pagos vencidos'}`}</span></button>
          <button className="overview-metric" onClick={() => navigate('/alumnos')}><span className="metric-top">Alumnos matriculados <Icon name="students" size={19} /></span><strong>{active}<small>en este ciclo</small></strong><span>{d.groups.length} {d.groups.length === 1 ? 'grupo' : 'grupos'} · {pending} {pending === 1 ? 'solicitud pendiente' : 'solicitudes pendientes'}</span></button>
          <button className="overview-metric" onClick={() => { setTab('attendance'); document.getElementById('prioridades')?.scrollIntoView({ behavior: 'smooth', block: 'nearest' }) }}><span className="metric-top">Asistencia por revisar <Icon name="clock" size={19} /></span><strong>{absences.length}<small>{absences.length === 1 ? 'alumno' : 'alumnos'}</small></strong><span>{absences.filter((entry) => entry.requires_decision).length} requieren una decisión de dirección</span></button>
        </div>
        <div className="overview-grid">
          <section className="priority-panel card" id="prioridades">
            <div className="panel-heading"><div><span className="eyebrow">SEGUIMIENTO</span><h2>Lo que necesita atención</h2></div><button className="text-action" onClick={() => navigate('/casos')}>Ver todo <Icon name="arrow" size={16} /></button></div>
            <div className="section-tabs" role="tablist" aria-label="Prioridades"><button role="tab" aria-selected={tab === 'debt'} onClick={() => setTab('debt')}>Cobranza <span>{debt.length}</span></button><button role="tab" aria-selected={tab === 'attendance'} onClick={() => setTab('attendance')}>Asistencia <span>{absences.length}</span></button></div>
            {tab === 'debt' ? (debt.length ? <div className="priority-list">{debt.slice(0,5).map((entry) => <button className="priority-row" key={entry.student_id} onClick={() => navigate(`/alumnos/${entry.student_id}`)}><span className="student-avatar">{entry.full_name.split(' ').slice(0,2).map((part) => part[0]).join('')}</span><span className="priority-person"><strong>{entry.full_name}</strong><span>Venció el {formatDate(entry.due_date)}</span></span><span className="priority-amount">{money(entry.balance ?? 0)}<small>Pendiente</small></span><Icon name="arrow" size={16} /></button>)}</div> : <div className="overview-empty"><span className="empty-check"><Icon name="check" size={24} /></span><h3>Pagos al día</h3><p>No hay cuotas vencidas en este periodo.</p></div>) : (absences.length ? <div className="priority-list">{absences.slice(0,5).map((entry) => <button className="priority-row" key={entry.student_id} onClick={() => navigate('/casos')}><span className="student-avatar">{entry.full_name.split(' ').slice(0,2).map((part) => part[0]).join('')}</span><span className="priority-person"><strong>{entry.full_name}</strong><span>{entry.absences} faltas · límite de revisión: {entry.review_threshold}</span></span><Badge tone={entry.requires_decision ? 'danger' : 'warn'}>{entry.requires_decision ? 'Revisar' : 'Contactar'}</Badge><Icon name="arrow" size={16} /></button>)}</div> : <div className="overview-empty"><span className="empty-check"><Icon name="check" size={24} /></span><h3>Sin alertas de asistencia</h3><p>Los alumnos están por debajo del límite de aviso.</p></div>)}
            {(tab === 'debt' ? debt.length : absences.length) > 5 && <p className="muted">Hay más alumnos en Seguimiento.</p>}
          </section>
          <aside className="overview-aside">
            <Card title="Así van tus grupos">{d.groups.length ? <div className="group-overview">{d.groups.slice(0,4).map((group) => <div key={group.id}><div className="group-overview-title"><strong>{group.name}</strong><span>{SHIFT_LABEL[group.shift]}</span></div>{d.caps[group.id] ? <SeatBar capacity={d.caps[group.id].capacity} occupied={d.caps[group.id].occupied} /> : <span className="muted">Cupo no disponible</span>}</div>)}</div> : <Empty>Aún no hay grupos en este ciclo.</Empty>}{access?.role === 'admin' && <button className="text-action" onClick={() => navigate('/grupos')}>Administrar grupos <Icon name="arrow" size={16} /></button>}</Card>
            <div className="enrollment-summary"><Icon name="book" size={22} /><div><h3>Matrículas por completar</h3><p>{pending} pendientes de inscripción · {exceptions} con autorización de pago.</p>{access?.role === 'admin' && <button className="text-action" onClick={() => navigate('/excepciones')}>Ver autorizaciones <Icon name="arrow" size={16} /></button>}</div></div>
          </aside>
        </div>
      </>}
    </Page>
  )
}
