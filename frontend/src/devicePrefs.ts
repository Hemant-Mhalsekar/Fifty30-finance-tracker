import { useSyncExternalStore } from 'react'

// Choices that belong to this device rather than the account: hiding the black card's amounts,
// vibrating on save,
// and which first-run tips were dismissed. Kept in localStorage; when it can't be used (private
// mode), the defaults apply for the visit.

export type DevicePrefs = {
  // The eye on Home's black card: its amounts only, nothing else in the app.
  hideCardAmounts: boolean
  vibrate: boolean
  // "Don't like the vibration?" is shown once, after the first save.
  vibrateHintShown: boolean
  tipsDismissed: boolean
  // Cycles whose leftover Wants money was moved to a goal or waved away (their start dates).
  sweptCycles: string[]
  // "Get the Android app" was closed on this phone on this day (YYYY-MM-DD); shown again after 30 days.
  appBannerClosedOn: string
}

const KEY = 'fifty30.devicePrefs'
const DEFAULTS: DevicePrefs = {
  hideCardAmounts: false,
  vibrate: true,
  vibrateHintShown: false,
  tipsDismissed: false,
  sweptCycles: [],
  appBannerClosedOn: '',
}

let current: DevicePrefs = read()
const listeners = new Set<() => void>()

function read(): DevicePrefs {
  try {
    const saved = JSON.parse(localStorage.getItem(KEY) ?? '{}') as Partial<DevicePrefs>
    return { ...DEFAULTS, ...saved }
  } catch {
    return { ...DEFAULTS }
  }
}

export function getPrefs(): DevicePrefs {
  return current
}

export function setPrefs(changes: Partial<DevicePrefs>): void {
  current = { ...current, ...changes }
  try {
    localStorage.setItem(KEY, JSON.stringify(current))
  } catch {
    // Not saved; still applies until the page is closed.
  }
  for (const listener of listeners) listener()
}

function subscribe(listener: () => void) {
  listeners.add(listener)
  return () => listeners.delete(listener)
}

export function usePrefs(): DevicePrefs {
  return useSyncExternalStore(subscribe, getPrefs, getPrefs)
}

/** A short buzz on phones that support it, when vibration is on. */
export function buzz(): void {
  if (!current.vibrate || !canVibrate()) return
  try {
    navigator.vibrate?.(30)
  } catch {
    // Not supported: nothing to do.
  }
}

/** True on a phone whose browser can vibrate (Android Chrome; not iPhones or computers). */
export function canVibrate(): boolean {
  try {
    return typeof navigator.vibrate === 'function' && matchMedia('(pointer: coarse)').matches
  } catch {
    return false
  }
}

/** After the first save that buzzed, once: where to turn it off. Empty otherwise. */
export function vibrationHint(): string {
  if (!current.vibrate || current.vibrateHintShown || !canVibrate()) return ''
  setPrefs({ vibrateHintShown: true })
  return " Don't like the vibration? Turn it off in Settings."
}
