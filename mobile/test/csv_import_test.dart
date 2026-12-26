import 'package:fifty30/core/csv_import.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('reads quoted cells, doubled quotes, line breaks in quotes, and semicolons', () {
    expect(parseCsv('a,b\n"x, y","say ""hi"""\r\n"two\nlines",3\n\n'), [
      ['a', 'b'],
      ['x, y', 'say "hi"'],
      ['two\nlines', '3'],
    ]);
    expect(parseCsv('\uFEFFDate;Amount\n01/02/2026;450')[1], ['01/02/2026', '450']);
  });

  test('reads amounts and dates the ways banks write them', () {
    expect(parseAmount('1,234.50'), 123450);
    expect(parseAmount('₹ 1,23,456'), 12345600);
    expect(parseAmount('(450.00)'), -45000);
    expect(parseAmount('450 Dr'), -45000);
    expect(parseAmount('450.5 CR'), 45050);
    expect(parseAmount('Zomato'), isNull);
    expect(parseDate('03/04/2026', true), '2026-04-03');
    expect(parseDate('03/04/2026', false), '2026-03-04');
    expect(parseDate('03-APR-2026', true), '2026-04-03');
    expect(parseDate('Apr 3, 2026', true), '2026-04-03');
    expect(parseDate('31/02/2026', true), isNull);
  });

  test('an HDFC-style statement: withdrawal and deposit columns, money in skipped', () {
    final rows = parseCsv([
      'Date,Narration,Chq./Ref.No.,Value Dt,Withdrawal Amt.,Deposit Amt.,Closing Balance',
      '01/12/26,UPI-ZOMATO-zomato@hdfc,0001,01/12/26,450.00,,10000.00',
      '02/12/26,SALARY DEC,0002,02/12/26,,50000.00,60000.00',
      '15/12/26,UPI-BLINKIT,0003,15/12/26,"1,332.00",,58668.00',
      'not a row',
    ].join('\n'));
    final mapping = guessMapping(rows);
    expect([mapping.header, mapping.date, mapping.description, mapping.amount, mapping.debit, mapping.credit],
        [true, 0, 1, -1, 4, 5]);
    final parsed = readLines(rows, mapping);
    expect(parsed.lines, [
      (date: '2026-12-01', description: 'UPI-ZOMATO-zomato@hdfc', amountPaise: 45000),
      (date: '2026-12-15', description: 'UPI-BLINKIT', amountPaise: 133200),
    ]);
    expect(parsed.skippedIn, 1);
    expect(parsed.unreadable, 1);
  });

  test('one signed amount column, and a file with no header', () {
    final signed = parseCsv('Transaction Date,Description,Amount\n2026-12-01,Swiggy,-546\n2026-12-02,Refund,120');
    final mapping = guessMapping(signed);
    expect([mapping.date, mapping.description, mapping.amount, mapping.negativeIsOut], [0, 1, 2, true]);
    expect(readLines(signed, mapping).lines, [(date: '2026-12-01', description: 'Swiggy', amountPaise: 54600)]);

    final bare = parseCsv('12/20/2026,Uber to office,230\n12/21/2026,Chai,40');
    final guessed = guessMapping(bare);
    expect([guessed.header, guessed.date, guessed.description, guessed.amount, guessed.dayFirst], [false, 0, 1, 2, false]);
    expect(readLines(bare, guessed).lines.first, (date: '2026-12-20', description: 'Uber to office', amountPaise: 23000));
  });
}
