export type IconName = 'home' | 'students' | 'groups' | 'payment' | 'followup' | 'transfer' | 'settings' | 'logout' | 'calendar' | 'arrow' | 'check' | 'menu' | 'close' | 'book' | 'shield' | 'clock'
const paths: Record<IconName, string> = {
  home: 'M3 10 12 3l9 7v10a1 1 0 0 1-1 1h-5v-7H9v7H4a1 1 0 0 1-1-1z',
  students: 'M16 21v-2a4 4 0 0 0-4-4H6a4 4 0 0 0-4 4v2M9 11a4 4 0 1 0 0-8 4 4 0 0 0 0 8m8-7a4 4 0 0 1 0 8m5 9v-2a4 4 0 0 0-3-3.87',
  groups: 'M3 3h7v7H3zm11 0h7v7h-7zM3 14h7v7H3zm11 0h7v7h-7z',
  payment: 'M2 5h20v14H2zM2 10h20M6 15h3',
  followup: 'M21 11.5a8.4 8.4 0 0 1-.9 3.8 8.5 8.5 0 0 1-7.6 4.7 8.4 8.4 0 0 1-3.8-.9L3 21l1.9-5.7a8.4 8.4 0 0 1-.9-3.8 8.5 8.5 0 0 1 4.7-7.6 8.4 8.4 0 0 1 3.8-.9h.5a8.5 8.5 0 0 1 8 8z',
  transfer: 'M4 7h16m-4-4 4 4-4 4M20 17H4m4-4-4 4 4 4',
  settings: 'M12 8a4 4 0 1 0 0 8 4 4 0 0 0 0-8m-2-5h4l.7 3 2.6 1.5 3-.9 2 3.5-2.2 2.1v3l2.2 2.1-2 3.5-3-.9-2.6 1.5-.7 3h-4l-.7-3-2.6-1.5-3 .9-2-3.5L4 14.5v-3L1.8 9.4l2-3.5 3 .9L9.3 5.3z',
  logout: 'M9 21H4V3h5m5 5 5 4-5 4m-7-4h12',
  calendar: 'M4 5h16v16H4zM16 3v4M8 3v4M4 11h16',
  arrow: 'M5 12h14m-5-5 5 5-5 5',
  check: 'm5 12 4 4L19 6',
  menu: 'M4 6h16M4 12h16M4 18h16',
  close: 'm6 6 12 12M6 18 18 6',
  book: 'M12 5v16M12 5C8 2 4 3 2 4v15c4-2 7-1 10 2m0-16c4-3 8-2 10-1v15c-4-2-7-1-10 2',
  shield: 'M12 3 3 7v6c0 5 9 9 9 9s9-4 9-9V7zM8 12l3 3 5-5',
  clock: 'M12 3a9 9 0 1 0 0 18 9 9 0 0 0 0-18m0 4v5l3 2',
}
export default function Icon({ name, size = 20 }: { name: IconName; size?: number }) {
  return <svg width={size} height={size} viewBox="0 0 24 24" fill="none" stroke="currentColor" strokeWidth="1.65" strokeLinecap="round" strokeLinejoin="round" aria-hidden="true"><path d={paths[name]} /></svg>
}
