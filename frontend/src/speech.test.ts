import { describe, expect, it } from 'vitest'
import { joinPhrases } from './speech'

describe('joinPhrases', () => {
  it('keeps every phrase, with spaces, so a pause never loses the words before it', () => {
    expect(joinPhrases(['I paid for', ' chai 40 rupees'])).toBe('I paid for chai 40 rupees')
    expect(joinPhrases(['chai 40', '', '  ', 'uber 230'])).toBe('chai 40 uber 230')
  })
})
