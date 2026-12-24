import { setPrefs, usePrefs } from '../devicePrefs'
import { EyeIcon, EyeOffIcon } from './icons'

/** Hides or shows every amount in the app, on this device. */
export default function HideAmountsButton({ className = 'icon-plain' }: { className?: string }) {
  const { hideAmounts } = usePrefs()
  const label = hideAmounts ? 'Show amounts' : 'Hide amounts'
  return (
    <button
      type="button"
      className={className}
      aria-pressed={hideAmounts}
      aria-label={label}
      title={label}
      onClick={() => setPrefs({ hideAmounts: !hideAmounts })}
    >
      {hideAmounts ? <EyeOffIcon size={18} /> : <EyeIcon size={18} />}
    </button>
  )
}
