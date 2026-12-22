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

/**
 * Listens once in Indian English. onText gets the words so far (spoken phrases joined, the one
 * still being spoken last); onDone runs when listening stops, with an error message if it failed.
 */
export function listen(onText: (text: string) => void, onDone: (error: string | null) => void): Listening | null {
  const Ctor = constructor()
  if (!Ctor) return null
  const recognition = new Ctor()
  recognition.lang = 'en-IN'
  recognition.interimResults = true
  recognition.continuous = false
  // Its other guesses, to catch "250 for" heard as "254".
  recognition.maxAlternatives = 4
  let error: string | null = null

  recognition.onresult = (e) => {
    let text = ''
    for (let i = 0; i < e.results.length; i++) {
      const result = e.results[i]
      const guesses: string[] = []
      for (let j = 0; j < result.length; j++) guesses.push(result[j].transcript)
      text += pickHeard(guesses)
    }
    onText(text.trim())
  }
  recognition.onerror = (e) => {
    error =
      e.error === 'not-allowed' || e.error === 'service-not-allowed'
        ? 'Microphone access is blocked. Allow it in the browser to speak.'
        : e.error === 'no-speech'
          ? "Didn't hear anything. Tap the mic and try again."
          : null
  }
  recognition.onend = () => onDone(error)
  recognition.start()
  return { stop: () => recognition.stop() }
}
