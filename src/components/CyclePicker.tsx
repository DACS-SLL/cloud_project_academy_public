import type { Cycle } from '../lib/types'
import { formatDate, todayLima } from '../lib/domain'
import Icon from './Icon'

export default function CyclePicker({ cycles, value, onChange }: { cycles: Cycle[]; value: string; onChange: (id: string) => void }) {
  const selected = cycles.find((cycle) => cycle.id === value)
  const today = todayLima()
  const status = selected ? (today < selected.start_date ? 'Próximo' : today > selected.end_date ? 'Finalizado' : 'En curso') : ''
  return (
    <div className="cycle-picker">
      <div className="cycle-picker-icon"><Icon name="calendar" size={21} /></div>
      <label>
        <span className="cycle-picker-label">Periodo académico</span>
        <select aria-label="Ciclo" value={value} onChange={(event) => onChange(event.target.value)}>
          {cycles.map((cycle) => <option key={cycle.id} value={cycle.id}>{cycle.name}</option>)}
        </select>
        {selected && <span className="cycle-picker-dates">{formatDate(selected.start_date)} — {formatDate(selected.end_date)}</span>}
      </label>
      {selected && <span className={`cycle-status ${status === 'En curso' ? 'is-current' : ''}`}><i />{status}</span>}
    </div>
  )
}
