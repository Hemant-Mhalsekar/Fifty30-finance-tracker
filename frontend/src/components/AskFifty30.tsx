import { useEffect, useRef, useState } from 'react'
import { askFifty30, type AskResult } from '../api'
import { formatPaiseShort, maskAmounts } from '../money'
import { listen, speechSupported, type Listening } from '../speech'
import { MicIcon, SparkIcon } from './icons'

type Props = {
  /** Show the expenses the answer counted (the page's own filters). */
  onShow: (filter: NonNullable<AskResult['filter']>) => void
}

const EXAMPLES = ['How much did I spend on Swiggy this month?', 'Where did my money go last month?']

/**
 * Ask Fifty30: a question in plain words. The AI only turns it into a search; Fifty30 adds up
 * the expenses and writes the answer, and "Show these expenses" lists exactly what was counted.
 */
export default function AskFifty30({ onShow }: Props) {
  const [question, setQuestion] = useState('')
  const [result, setResult] = useState<AskResult | null>(null)
  const [error, setError] = useState<string | null>(null)
  const [asking, setAsking] = useState(false)
  const [listening, setListening] = useState(false)
  const listener = useRef<Listening | null>(null)
  const latest = useRef('')
  const canSpeak = speechSupported()

  useEffect(() => () => listener.current?.stop(), [])

  function change(value: string) {
    latest.current = value
    setQuestion(value)
  }

  async function ask(value = latest.current) {
    const text = value.trim()
    if (!text || asking) return
    setAsking(true)
    setError(null)
    try {
      setResult(await askFifty30(text))
    } catch (e) {
      setResult(null)
      setError(e instanceof Error ? e.message : 'Something went wrong')
    } finally {
      setAsking(false)
    }
  }

  function toggleMic() {
    if (listening) {
      listener.current?.stop()
      return
    }
    setError(null)
    listener.current = listen(
      (words) => change(words),
      (problem) => {
        setListening(false)
        listener.current = null
        if (problem) setError(problem)
        else if (latest.current.trim()) void ask()
      },
    )
    setListening(listener.current !== null)
  }

  return (
    <section className="card stack ask" aria-labelledby="ask-title">
      <h2 id="ask-title" className="smart-add-title">
        <SparkIcon /> Ask Fifty30
      </h2>
      <form
        className="ask-form"
        onSubmit={(e) => {
          e.preventDefault()
          void ask()
        }}
      >
        <input
          aria-label="Your question"
          placeholder="Ask about your spending"
          maxLength={300}
          value={question}
          onChange={(e) => change(e.target.value)}
        />
        {canSpeak && (
          <button
            type="button"
            className="icon secondary"
            aria-label={listening ? 'Stop listening' : 'Ask by voice'}
            aria-pressed={listening}
            onClick={toggleMic}
          >
            <MicIcon />
          </button>
        )}
        <button type="submit" disabled={!question.trim() || asking || listening}>
          {asking ? 'Asking…' : 'Ask'}
        </button>
      </form>
      {!result && !error && (
        <div className="chips">
          {EXAMPLES.map((example) => (
            <button
              key={example}
              type="button"
              className="chip"
              onClick={() => {
                change(example)
                void ask(example)
              }}
            >
              {example}
            </button>
          ))}
        </div>
      )}
      {error && (
        <p className="error" role="alert">
          {error}
        </p>
      )}
      {result && (
        <div role="status" className="ask-answer">
          {result.answer ? <p className="answer">{maskAmounts(result.answer)}</p> : <p className="muted">{result.message}</p>}
          {result.breakdown.length > 0 && (
            <ul className="ask-breakdown">
              {result.breakdown.map((part) => (
                <li key={part.label}>
                  <span className="ask-label">{part.label}</span>
                  <span className="ask-bar" aria-hidden="true">
                    <span style={{ width: `${(part.totalPaise / result.breakdown[0].totalPaise) * 100}%` }} />
                  </span>
                  <span className="num">{formatPaiseShort(part.totalPaise)}</span>
                </li>
              ))}
            </ul>
          )}
          <div className="row-actions">
            {result.filter && result.count > 0 && (
              <button type="button" className="outline" onClick={() => onShow(result.filter!)}>
                Show these expenses
              </button>
            )}
            <button
              type="button"
              className="link"
              onClick={() => {
                setResult(null)
                change('')
              }}
            >
              Clear
            </button>
          </div>
        </div>
      )}
    </section>
  )
}
