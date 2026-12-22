// Speech recognition hears "two fifty for groceries" as "254 groceries" ("for" became the 4), and
// "500 to Rahul" as "5002 Rahul". It also returns its other guesses, so a guess without that
// pattern is preferred when there is one.

const OK_AFTER = '(?:rs|inr|rupees?|bucks|only|for|to|too|and|yesterday|today|at|on|in|each|per)\\b'

/** An amount of 2+ digits ending in 4 or 2 with a word straight after it, and no "for" or "to". */
const SWALLOWED = new RegExp(`\\b\\d+[42]\\s+(?!${OK_AFTER})\\p{L}`, 'iu')

export function maySwallowForOrTo(text: string): boolean {
  return SWALLOWED.test(text)
}

/**
 * The best of the recognizer's guesses (most likely first): the first one, unless it may have
 * swallowed a "for" or "to" and another guess with an amount doesn't.
 */
export function pickHeard(guesses: string[]): string {
  const first = guesses[0] ?? ''
  if (!maySwallowForOrTo(first)) return first
  return guesses.slice(1).find((g) => /\d/.test(g) && !maySwallowForOrTo(g)) ?? first
}
