import { useEffect, useState } from 'react'
import type { Cycle } from './types'
import { useSession } from './session'
import { todayLima } from './domain'

export function useSelectedCycle(cycles: Cycle[] | null) {
  const { access } = useSession()
  const key = `academia:cycle:${access?.academy_id ?? ''}`
  const [value, setValue] = useState('')
  useEffect(() => {
    if (!cycles?.length) return
    let previous = ''
    try { previous = localStorage.getItem(key) ?? '' } catch { /* Preferences are optional. */ }
    const today = todayLima()
    const selected = cycles.find((cycle) => cycle.id === previous) ?? cycles.find((cycle) => cycle.start_date <= today && today <= cycle.end_date) ?? cycles[0]
    setValue(selected.id)
  }, [cycles, key])
  const select = (id: string) => { setValue(id); try { localStorage.setItem(key, id) } catch { /* Keep this session usable. */ } }
  return [value, select] as const
}
