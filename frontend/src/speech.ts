import { pickHeard } from './heard'

// Speech-to-text with the browser's own engine (Chrome and Edge; not Firefox). Only the words
// reach Fifty30. Typed loosely because the Web Speech API is not in TypeScript's DOM types.

type RecognitionResult = { isFinal: boolean; length: number; [i: number]: { transcript: string } }
type RecognitionEvent = { resultIndex: number; results: { length: number; [i: number]: RecognitionResult } }

type Recognition = {
  lang: string
  interimResults: boolean
  maxAlternatives: number
  continuous: boolean
  onresult: ((e: RecognitionEvent) => void) | null
  onerror: ((e: { error: string }) => void) | null
  onend: (() => void) | null
  start(): void
  stop(): void
}

type RecognitionConstructor = new () => Recognition

function constructor(): RecognitionConstructor | null {
  const w = window as unknown as { SpeechRecognition?: RecognitionConstructor; webkitSpeechRecognition?: RecognitionConstructor }
  return w.SpeechRecognition ?? w.webkitSpeechRecognition ?? null
}

export function speechSupported(): boolean {
  return constructor() !== null
}

export type Listening = { stop(): void }

// Quiet this long after the last words means the person is done (a pause to think isn't).
export const SILENCE_MS = 4000
// The most one listen may run.
export const MAX_LISTEN_MS = 45_000

/** Joins the recognizer's phrases (each its best guess) with spaces: "chai 40" + "uber 230". */
export function joinPhrases(phrases: string[]): string {
  return phrases
    .map((p) => p.trim())
    .filter(Boolean)
    .join(' ')
}

/**
 * Listens in Indian English through pauses: the browser's own end-of-speech is ignored, and
 * listening stops after SILENCE_MS of quiet, at MAX_LISTEN_MS, or when stop() is called. onText
 * gets everything said so far; onDone runs once, with an error message if it failed.
 */
export function listen(onText: (text: string) => void, onDone: (error: string | null) => void): Listening | null {
  const Ctor = constructor()
  if (!Ctor) return null
  let recognition = new Ctor()
  let error: string | null = null
  let stopped = false
  let finished = false
  // Phrases from earlier sessions: Chrome ends a session on its own now and then, and it's restarted.
  const before: string[] = []
  let current: string[] = []
  let silence = 0
  const started = Date.now()

  const finish = () => {
    if (finished) return
    finished = true
    window.clearTimeout(silence)
    onDone(error)
  }
  const quietFor = (ms: number) => {
    window.clearTimeout(silence)
    silence = window.setTimeout(() => {
      stopped = true
      recognition.stop()
    }, ms)
  }

  const start = () => {
    recognition.lang = 'en-IN'
    recognition.interimResults = true
    recognition.continuous = true
    // Its other guesses, to catch "250 for" heard as "254".
    recognition.maxAlternatives = 4
    recognition.onresult = (e) => {
      current = []
      for (let i = 0; i < e.results.length; i++) {
        const result = e.results[i]
        const guesses: string[] = []
        for (let j = 0; j < result.length; j++) guesses.push(result[j].transcript)
        current.push(pickHeard(guesses))
      }
      onText(joinPhrases([...before, ...current]))
      quietFor(SILENCE_MS)
    }
    recognition.onerror = (e) => {
      if (e.error === 'no-speech' || e.error === 'aborted') return
      error =
        e.error === 'not-allowed' || e.error === 'service-not-allowed'
          ? 'Microphone access is blocked. Allow it in the browser to speak.'
          : e.error === 'network'
            ? "Speech recognition couldn't reach the internet. Check your connection and try again."
            : "Listening stopped. Tap the mic and try again."
      stopped = true
    }
    recognition.onend = () => {
      before.push(...current)
      current = []
      // Ended by the browser in a pause: carry on, unless it's been too long.
      if (!stopped && Date.now() - started < MAX_LISTEN_MS) {
        recognition = new Ctor()
        start()
        return
      }
      if (!error && before.length === 0) error = "Didn't hear anything. Tap the mic and try again."
      finish()
    }
    recognition.start()
  }

  start()
  // Nothing at all for a while: stop, so the mic isn't left on.
  quietFor(SILENCE_MS + 4000)
  window.setTimeout(() => {
    stopped = true
    recognition.stop()
  }, MAX_LISTEN_MS)
  return {
    stop: () => {
      stopped = true
      recognition.stop()
    },
  }
}
