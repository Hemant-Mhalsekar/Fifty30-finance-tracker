import { useId, useState } from 'react'

// Common picks for money categories; any other emoji can be typed or pasted.
const EMOJIS = [
  '🏠', '🛒', '🍽️', '🍔', '☕', '🚗', '🚕', '⛽', '💡', '📱',
  '💊', '🏥', '🎬', '🎮', '🎵', '📚', '🎓', '✈️', '🏖️', '🎁',
  '👕', '💄', '🐶', '👶', '🏋️', '💰', '📈', '🏦', '💳', '📦',
]

type Props = {
  value: string | null
  onChange: (emoji: string | null) => void
  disabled?: boolean
  label?: string
}

/** A button showing the chosen emoji; opens a grid of common ones, a box for any other, and "None". */
export default function EmojiPicker({ value, onChange, disabled, label = 'Emoji' }: Props) {
  const [open, setOpen] = useState(false)
  const [typed, setTyped] = useState('')
  const id = useId()
  const pick = (emoji: string | null) => {
    onChange(emoji)
    setOpen(false)
    setTyped('')
  }
  return (
    <div className="emoji-picker">
      <button
        type="button"
        className="secondary emoji-button"
        aria-expanded={open}
        aria-controls={id}
        aria-label={value ? `${label}: ${value}. Change it` : `Choose an ${label.toLowerCase()}`}
        disabled={disabled}
        onClick={() => setOpen((o) => !o)}
      >
        {value ? <span className="emoji-glyph">{value}</span> : 'Emoji'}
      </button>
      {open && (
        <div className="emoji-panel" id={id}>
          <div className="emoji-grid" role="group" aria-label="Pick an emoji">
            {EMOJIS.map((e) => (
              <button
                key={e}
                type="button"
                className="emoji-option"
                aria-pressed={value === e}
                aria-label={e}
                onClick={() => pick(e)}
              >
                {e}
              </button>
            ))}
          </div>
          <div className="inline-fields">
            <input
              aria-label="Or type or paste an emoji"
              placeholder="Or paste one"
              value={typed}
              maxLength={16}
              onChange={(e) => setTyped(e.target.value)}
            />
            <button type="button" className="secondary" disabled={!typed.trim()} onClick={() => pick(typed.trim())}>
              Use
            </button>
            {value && (
              <button type="button" className="ghost" onClick={() => pick(null)}>
                No emoji
              </button>
            )}
          </div>
        </div>
      )}
    </div>
  )
}
