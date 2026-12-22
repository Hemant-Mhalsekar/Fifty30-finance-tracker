import { describe, expect, it } from 'vitest'
import { maySwallowForOrTo, pickHeard } from './heard'

describe('maySwallowForOrTo', () => {
  it('spots an amount ending in 4 or 2 with a word straight after', () => {
    expect(maySwallowForOrTo('I paid 254 groceries')).toBe(true)
    expect(maySwallowForOrTo('sent 5002 Rahul')).toBe(true)
  })

  it('leaves amounts that are fine alone', () => {
    expect(maySwallowForOrTo('I paid 250 for groceries')).toBe(false)
    expect(maySwallowForOrTo('groceries 254')).toBe(false)
    expect(maySwallowForOrTo('254 rupees for groceries')).toBe(false)
    expect(maySwallowForOrTo('chai 4 cups')).toBe(false)
    expect(maySwallowForOrTo('uber 230 yesterday')).toBe(false)
  })
})

describe('pickHeard', () => {
  it('prefers a guess that kept the "for"', () => {
    expect(pickHeard(['I paid 254 groceries', 'I paid 250 for groceries'])).toBe('I paid 250 for groceries')
  })

  it('keeps the first guess when it is fine, or when no other guess is better', () => {
    expect(pickHeard(['chai 40', 'try 40'])).toBe('chai 40')
    expect(pickHeard(['I paid 254 groceries', 'I paid to groceries'])).toBe(
      'I paid 254 groceries',
    )
    expect(pickHeard([])).toBe('')
  })
})
