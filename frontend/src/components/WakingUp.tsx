import { useEffect, useState } from 'react'
import { BrandLockup } from './icons'

// A Render free-tier cold start usually takes about 2 to 2.5 minutes.
const TYPICAL_START_SECONDS = 150
// A warm server answers at once: the preview only appears for a real wait, so it never flashes.
const PREVIEW_AFTER_SECONDS = 3

/**
 * What a visitor sees while the free server wakes up, on the whole screen: how long it has been, a
 * rough progress bar, and a look at the app in the meantime. Wide screens get the app's previews
 * large on the right; phones get one column.
 */
export default function WakingUp() {
  const [seconds, setSeconds] = useState(0)

  useEffect(() => {
    const started = Date.now()
    const timer = window.setInterval(() => setSeconds(Math.floor((Date.now() - started) / 1000)), 1000)
    return () => window.clearInterval(timer)
  }, [])

  // Never reaches the end on its own: it is an estimate, and the page moves on as soon as the server is up.
  const progress = Math.min(95, Math.round((seconds / TYPICAL_START_SECONDS) * 100))
  const clock = `${Math.floor(seconds / 60)}:${String(seconds % 60).padStart(2, '0')}`
  const preview = seconds >= PREVIEW_AFTER_SECONDS

  return (
    <main className={preview ? 'waking-screen with-art' : 'waking-screen'}>
      <div className="waking-main">
        <BrandLockup />
        <h1 className="waking-title">Split every pay cycle 50/30/20 into needs, wants and savings.</h1>
        <p className="tagline">See where your salary goes, from the website or the Android app.</p>

        <div className="card stack waking-status" role="status">
          <p className="waking-head">
            <strong>Waking up the server…</strong>
            {preview && <span className="muted num">{clock}</span>}
          </p>
          {preview && (
            <div
              className="waking-bar"
              role="progressbar"
              aria-label="Server start-up, estimated"
              aria-valuemin={0}
              aria-valuemax={100}
              aria-valuenow={progress}
            >
              <span style={{ width: `${progress}%` }} />
            </div>
          )}
          <p className="muted">
            It runs on a free plan that sleeps when nobody is using it, so the first visit can take up to 3 minutes.
            The page continues by itself.
          </p>
        </div>

        {preview && (
          <section className="waking-preview" aria-labelledby="preview-title">
            <h2 id="preview-title">While you wait</h2>
            <ul className="waking-points">
              <li>Each pay cycle is split into needs, wants and savings (50/30/20 or a preset).</li>
              <li>Every expense is measured against that plan, with a daily limit and alerts.</li>
              <li>Smart add reads bank messages, photos of bills and what you say; Ask Fifty30 answers questions.</li>
              <li>Reports by week, cycle, category and year, and an Android app on the same account.</li>
            </ul>
            <p className="muted">
              When the server is up, tap <strong>Try the demo</strong> to look around a sample account without
              signing up.
            </p>
          </section>
        )}
      </div>

      {preview && (
        <div className="waking-art">
          <img
            src="/preview/phone-dashboard.webp"
            width={180}
            height={390}
            alt="Dashboard: what you can spend today, needs, wants and savings against the plan"
          />
          <img
            src="/preview/phone-reports.webp"
            width={180}
            height={390}
            alt="This cycle report: income, spending and savings compared with the same day last cycle"
          />
        </div>
      )}
    </main>
  )
}
