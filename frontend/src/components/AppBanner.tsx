import { setPrefs, usePrefs } from '../devicePrefs'
import { addDays, todayIst } from '../dates'
import { CloseIcon, DownloadAppIcon } from './icons'

// The newest release's APK under a name that never changes (the release workflow uploads it as
// fifty30.apk), so this link always downloads the latest app.
const APK_URL = 'https://github.com/Hemant-Mhalsekar/Fifty30-finance-tracker/releases/latest/download/fifty30.apk'
const HIDE_DAYS = 30

/**
 * On an Android phone's browser: "Get the Fifty30 app", straight to the APK. Not on iPhones (no app)
 * or computers. Closing it hides it on this phone for 30 days.
 */
export default function AppBanner() {
  const { appBannerClosedOn } = usePrefs()
  const android = typeof navigator !== 'undefined' && /Android/i.test(navigator.userAgent)
  if (!android) return null
  if (appBannerClosedOn && addDays(appBannerClosedOn, HIDE_DAYS) > todayIst()) return null
  return (
    <aside className="app-banner" aria-label="Android app">
      <span className="badge-icon" aria-hidden="true">
        <DownloadAppIcon size={22} />
      </span>
      <span className="app-banner-text">
        <strong>Get the Fifty30 app</strong>
        <small>Faster, works offline, catches bank payments. Free.</small>
      </span>
      <a className="button small" href={APK_URL}>
        Download
      </a>
      <button
        type="button"
        className="icon-plain"
        aria-label="Not now"
        onClick={() => setPrefs({ appBannerClosedOn: todayIst() })}
      >
        <CloseIcon size={18} />
      </button>
    </aside>
  )
}
