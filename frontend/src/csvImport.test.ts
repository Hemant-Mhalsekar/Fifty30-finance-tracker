import { describe, expect, it } from 'vitest'
import { guessMapping, parseAmount, parseCsv, parseDate, readLines } from './csvImport'

describe('csv import', () => {
  it('reads quoted cells, doubled quotes, line breaks in quotes, and other separators', () => {
    expect(parseCsv('a,b\n"x, y","say ""hi"""\r\n"two\nlines",3\n\n')).toEqual([
      ['a', 'b'],
      ['x, y', 'say "hi"'],
      ['two\nlines', '3'],
    ])
    expect(parseCsv('\uFEFFDate;Amount\n01/02/2026;450')).toEqual([
      ['Date', 'Amount'],
      ['01/02/2026', '450'],
    ])
    expect(parseCsv('Date\tAmount\n01/02/2026\t450')[1]).toEqual(['01/02/2026', '450'])
  })

  it('reads amounts the ways banks write them', () => {
    expect(parseAmount('1,234.50')).toBe(123450)
    expect(parseAmount('₹ 1,23,456')).toBe(12345600)
    expect(parseAmount('-450')).toBe(-45000)
    expect(parseAmount('(450.00)')).toBe(-45000)
    expect(parseAmount('450 Dr')).toBe(-45000)
    expect(parseAmount('450.5 CR')).toBe(45050)
    expect(parseAmount('Rs. 99')).toBe(9900)
    expect(parseAmount('')).toBeNull()
    expect(parseAmount('Zomato')).toBeNull()
    expect(parseAmount('12.345')).toBeNull()
  })

  it('reads dates, day first unless told otherwise', () => {
    expect(parseDate('2026-04-03', true)).toBe('2026-04-03')
    expect(parseDate('03/04/2026', true)).toBe('2026-04-03')
    expect(parseDate('03/04/2026', false)).toBe('2026-03-04')
    expect(parseDate('3-4-26', true)).toBe('2026-04-03')
    expect(parseDate('03 Apr 2026', true)).toBe('2026-04-03')
    expect(parseDate('03-APR-2026', true)).toBe('2026-04-03')
    expect(parseDate('Apr 3, 2026', true)).toBe('2026-04-03')
    expect(parseDate('03/04/2026 14:22:10', true)).toBe('2026-04-03')
    expect(parseDate('31/02/2026', true)).toBeNull()
    expect(parseDate('13/13/2026', true)).toBeNull()
    expect(parseDate('Narration', true)).toBeNull()
  })

  it('guesses an HDFC-style statement with separate withdrawal and deposit columns', () => {
    const rows = parseCsv(
      [
        'Date,Narration,Chq./Ref.No.,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance',
        '01/12/26,UPI-ZOMATO-zomato@hdfc,0001,01/12/26,450.00,,10000.00',
        '02/12/26,SALARY DEC,0002,02/12/26,,50000.00,60000.00',
        '15/12/26,UPI-BLINKIT,0003,15/12/26,"1,332.00",,58668.00',
        'not a row',
      ].join('\n'),
    )
    const mapping = guessMapping(rows)
    expect(mapping).toMatchObject({ header: true, date: 0, description: 1, amount: -1, debit: 4, credit: 5, dayFirst: true })
    expect(readLines(rows, mapping)).toEqual({
      lines: [
        { date: '2026-12-01', description: 'UPI-ZOMATO-zomato@hdfc', amountPaise: 45000 },
        { date: '2026-12-15', description: 'UPI-BLINKIT', amountPaise: 133200 },
      ],
      skippedIn: 1,
      unreadable: 1,
    })
  })

  it('guesses one signed amount column, and a file with no header', () => {
    const signed = parseCsv('Transaction Date,Description,Amount\n2026-12-01,Swiggy,-546\n2026-12-02,Refund,120')
    const mapping = guessMapping(signed)
    expect(mapping).toMatchObject({ date: 0, description: 1, amount: 2, sign: 'negative' })
    expect(readLines(signed, mapping).lines).toEqual([{ date: '2026-12-01', description: 'Swiggy', amountPaise: 54600 }])
    expect(readLines(signed, mapping).skippedIn).toBe(1)

    const bare = parseCsv('12/20/2026,Uber to office,230\n12/21/2026,Chai,40')
    const guessed = guessMapping(bare)
    expect(guessed).toMatchObject({ header: false, date: 0, description: 1, amount: 2, sign: 'all', dayFirst: false })
    expect(readLines(bare, guessed).lines[0]).toEqual({ date: '2026-12-20', description: 'Uber to office', amountPaise: 23000 })
  })
})
