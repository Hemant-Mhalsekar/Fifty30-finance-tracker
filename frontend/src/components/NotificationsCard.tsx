import { useEffect, useState } from 'react'
import { getNotificationSettings, updateNotificationSettings, type NotificationSettings } from '../api'

const KINDS: { key: keyof NotificationSettings; label: string; hint: string }[] = [
  {
    key: 'recurringDue',
    label: 'Recurring payment due',
    hint: 'In the morning on the day rent, a SIP or a bill is due.',
  },
  { key: 'eveningReminder', label: 'Evening reminder', hint: 'At about 9 pm, only if nothing was logged that day.' },
  {
    key: 'budgetAlerts',
    label: 'Budget alerts',
    hint: 'When needs, wants or a category with a limit reach 80% and 100%.',
  },
  {
    key: 'cycleSummary',
    label: 'New cycle and weekly summary',
    hint: 'On pay day, and a short summary on Sunday evening.',
  },
  { key: 'goalMilestones', label: 'Goal milestones', hint: 'When a goal is a quarter, half, three quarters and all saved.' },
]

// Which kinds of notification to get. They are saved for the account and sent to the Android
// app; the website itself does not show notifications.
export default function NotificationsCard() {
  const [settings, setSettings] = useState<NotificationSettings | null>(null)
  const [busy, setBusy] = useState(false)
  const [error, setError] = useState<string | null>(null)

  useEffect(() => {
    let cancelled = false
    getNotificationSettings()
      .then((saved) => !cancelled && setSettings(saved))
      .catch((e: unknown) => !cancelled && setError(e instanceof Error ? e.message : 'Something went wrong'))
    return () => {
      cancelled = true
    }
  }, [])

  async function toggleKind(key: keyof NotificationSettings, on: boolean) {
    if (!settings) return
    const previous = settings
    const next = { ...settings, [key]: on }
    // Shown at once; put back if the server refuses.
    setSettings(next)
    setBusy(true)
    setError(null)
    try {
      setSettings(await updateNotificationSettings(next))
    } catch (e) {
      setSettings(previous)
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setBusy(false)
    }
  }

  return (
    <article className="card notifications-card" aria-labelledby="notifications-title">
      <h2 id="notifications-title">Notifications</h2>
      <p className="muted">Sent to the Fifty30 Android app. Choose what it tells you about.</p>
      {settings && (
        <fieldset className="field notification-kinds">
          <legend>Notify me about</legend>
          {KINDS.map((kind) => (
            <label key={kind.key} className="switch-row">
              <input
                type="checkbox"
                role="switch"
                checked={settings[kind.key]}
                disabled={busy}
                onChange={(e) => void toggleKind(kind.key, e.target.checked)}
              />
              <span className="track" aria-hidden="true" />
              <span className="text">
                {kind.label}
                <small className="hint">{kind.hint}</small>
              </span>
            </label>
          ))}
        </fieldset>
      )}
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
    </article>
  )
}
