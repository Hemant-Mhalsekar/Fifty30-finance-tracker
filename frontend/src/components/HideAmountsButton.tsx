import { setPrefs, usePrefs } from '../devicePrefs'
import { EyeIcon, EyeOffIcon } from './icons'

/** The eye on Home's black card: hides or shows that card's amounts, on this device. */
export default function HideAmountsButton({ className = 'icon-plain' }: { className?: string }) {
  const { hideCardAmounts } = usePrefs()
  const label = hideCardAmounts ? 'Show amounts' : 'Hide amounts'
  return (
    <button
      type="button"
      className={className}
      aria-pressed={hideCardAmounts}
      aria-label={label}
      title={label}
      onClick={() => setPrefs({ hideCardAmounts: !hideCardAmounts })}
    >
      {hideCardAmounts ? <EyeOffIcon size={18} /> : <EyeIcon size={18} />}
    </button>
  )
}
