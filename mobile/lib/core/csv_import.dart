// Bank and UPI statements as CSV, read on the phone: only the rows picked go to the server.
// The website's copy is frontend/src/csvImport.ts; keep the two in step.

const maxImportRows = 1000;

/// Which column is which. -1 is "none".
class CsvMapping {
  const CsvMapping({
    required this.header,
    required this.date,
    required this.description,
    required this.amount,
    required this.debit,
    required this.credit,
    required this.negativeIsOut,
    required this.dayFirst,
  });

  /// The first row names the columns.
  final bool header;
  final int date;
  final int description;

  /// One amount column, or -1 when the file has separate money-out and money-in columns.
  final int amount;

  /// Money out (debit / withdrawal), used when [amount] is -1.
  final int debit;

  /// Money in (credit / deposit): rows with only this are skipped.
  final int credit;

  /// With one amount column: only negative amounts are spending (else every row is).
  final bool negativeIsOut;

  /// 03/04/2026 is 3 April (day first, as in India) or 4 March.
  final bool dayFirst;

  CsvMapping copyWith({
    bool? header,
    int? date,
    int? description,
    int? amount,
    int? debit,
    int? credit,
    bool? negativeIsOut,
    bool? dayFirst,
  }) =>
      CsvMapping(
        header: header ?? this.header,
        date: date ?? this.date,
        description: description ?? this.description,
        amount: amount ?? this.amount,
        debit: debit ?? this.debit,
        credit: credit ?? this.credit,
        negativeIsOut: negativeIsOut ?? this.negativeIsOut,
        dayFirst: dayFirst ?? this.dayFirst,
      );

  bool get ready => date >= 0 && description >= 0 && (amount >= 0 || debit >= 0);
}

typedef StatementLine = ({String date, String description, int amountPaise});

typedef ParsedStatement = ({List<StatementLine> lines, int skippedIn, int unreadable});

/// RFC 4180 CSV: quoted cells, doubled quotes, separators and line breaks inside quotes. Semicolons and tabs too.
List<List<String>> parseCsv(String text) {
  final clean = text.startsWith('\uFEFF') ? text.substring(1) : text;
  final firstLine = clean.split(RegExp(r'\r?\n')).first;
  int count(String ch) => ch.allMatches(firstLine).length;
  final sep = count('\t') > count(',') ? '\t' : (count(';') > count(',') ? ';' : ',');
  final rows = <List<String>>[];
  var row = <String>[];
  final cell = StringBuffer();
  var quoted = false;
  void endCell() {
    row.add(cell.toString().trim());
    cell.clear();
  }

  void endRow() {
    endCell();
    if (row.any((c) => c.isNotEmpty)) rows.add(row);
    row = <String>[];
  }

  for (var i = 0; i < clean.length; i++) {
    final ch = clean[i];
    if (quoted) {
      if (ch == '"') {
        if (i + 1 < clean.length && clean[i + 1] == '"') {
          cell.write('"');
          i++;
        } else {
          quoted = false;
        }
      } else {
        cell.write(ch);
      }
    } else if (ch == '"' && cell.toString().trim().isEmpty) {
      quoted = true;
      cell.clear();
    } else if (ch == sep) {
      endCell();
    } else if (ch == '\n' || ch == '\r') {
      if (ch == '\r' && i + 1 < clean.length && clean[i + 1] == '\n') i++;
      endRow();
    } else {
      cell.write(ch);
    }
  }
  endRow();
  return rows;
}

// Whole words, so "dr" doesn't match "address" and "cr" doesn't match "description".
bool _has(String name, List<String> words) =>
    words.any((w) => RegExp('(^|[^a-z])${RegExp.escape(w)}([^a-z]|\$)').hasMatch(name));

/// Guesses which column is which from the header names, and how dates and amounts are written.
CsvMapping guessMapping(List<List<String>> rows) {
  final first = [for (final c in rows.isEmpty ? const <String>[] : rows.first) c.toLowerCase()];
  final header = first.isNotEmpty &&
      first.every((c) => parseAmount(c) == null && parseDate(c, true) == null && parseDate(c, false) == null);
  int find(List<String> words, [List<int> not = const []]) {
    if (!header) return -1;
    for (var i = 0; i < first.length; i++) {
      if (!not.contains(i) && _has(first[i], words)) return i;
    }
    return -1;
  }

  var date = find(['txn date', 'transaction date', 'date']);
  var description = find(['narration', 'description', 'particulars', 'remarks', 'details', 'merchant', 'payee', 'note']);
  final debit = find(['debit', 'withdrawal', 'dr', 'paid out', 'money out', 'spent']);
  final credit = find(['credit', 'deposit', 'cr', 'paid in', 'money in', 'received'], [debit]);
  var amount = debit >= 0 ? -1 : find(['amount', 'amt', 'value', 'inr', 'rs']);
  final body = header ? rows.skip(1).toList() : rows;
  final sample = body.take(20).toList();
  final width = rows.fold<int>(0, (w, r) => r.length > w ? r.length : w);
  String at(List<String> r, int c) => c >= 0 && c < r.length ? r[c] : '';
  double share(bool Function(String) test, int col) =>
      sample.isEmpty ? 0 : sample.where((r) => test(at(r, col))).length / sample.length;
  if (date < 0) {
    for (var c = 0; c < width && date < 0; c++) {
      if (share((s) => parseDate(s, true) != null || parseDate(s, false) != null, c) > 0.6) date = c;
    }
  }
  if (amount < 0 && debit < 0) {
    for (var c = width - 1; c >= 0 && amount < 0; c--) {
      if (c != date && share((s) => parseAmount(s) != null, c) > 0.6) amount = c;
    }
  }
  if (description < 0) {
    var longest = 0.0;
    for (var c = 0; c < width; c++) {
      if (c == date || c == amount || c == debit || c == credit) continue;
      final avg = sample.fold<int>(0, (t, r) => t + at(r, c).length) / (sample.isEmpty ? 1 : sample.length);
      if (avg > longest) {
        longest = avg;
        description = c;
      }
    }
  }
  final negatives = amount >= 0 && sample.any((r) => (parseAmount(at(r, amount)) ?? 0) < 0);
  // 13/04/2026 can only be day first; 04/13/2026 only month first. Day first otherwise (India).
  final monthFirst = date >= 0 &&
      sample.any((r) => parseDate(at(r, date), true) == null && parseDate(at(r, date), false) != null);
  return CsvMapping(
    header: header,
    date: date,
    description: description,
    amount: amount,
    debit: amount >= 0 ? -1 : debit,
    credit: credit,
    negativeIsOut: negatives,
    dayFirst: !monthFirst,
  );
}

/// Paise from "1,234.50", "₹ 1,23,456", "-450", "(450.00)", "450 Dr" or "450 CR". Negative for
/// money out written as such. null when it isn't an amount.
int? parseAmount(String raw) {
  var s = raw.trim().toLowerCase();
  if (s.isEmpty) return null;
  var negative = false;
  final dr = RegExp(r'\bdr\.?$');
  final cr = RegExp(r'\bcr\.?$');
  if (dr.hasMatch(s)) {
    negative = true;
    s = s.replaceFirst(dr, '');
  } else if (cr.hasMatch(s)) {
    s = s.replaceFirst(cr, '');
  }
  s = s.replaceAll(RegExp(r'₹|rs\.?|inr'), '').replaceAll(RegExp(r'[,\s]'), '');
  if (s.length >= 2 && s.startsWith('(') && s.endsWith(')')) {
    negative = true;
    s = s.substring(1, s.length - 1);
  }
  if (s.startsWith('-')) {
    negative = !negative;
    s = s.substring(1);
  } else if (s.startsWith('+')) {
    s = s.substring(1);
  }
  if (!RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(s)) return null;
  final parts = s.split('.');
  final paise = int.parse(parts[0]) * 100 + (parts.length > 1 ? int.parse(parts[1].padRight(2, '0')) : 0);
  return negative ? -paise : paise;
}

const _months = ['jan', 'feb', 'mar', 'apr', 'may', 'jun', 'jul', 'aug', 'sep', 'oct', 'nov', 'dec'];

/// "2026-04-03", "03/04/2026", "3-4-26", "03 Apr 2026", "03-APR-2026", "Apr 3, 2026" (a time after it is ignored).
String? parseDate(String raw, bool dayFirst) {
  final s = raw.trim().toLowerCase().replaceFirst(RegExp(r'[t ]\d{1,2}:\d{2}.*$'), '').trim();
  int y, m, d;
  if (RegExp(r'^(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})$').firstMatch(s) case final x?) {
    y = int.parse(x.group(1)!);
    m = int.parse(x.group(2)!);
    d = int.parse(x.group(3)!);
  } else if (RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2}|\d{4})$').firstMatch(s) case final x?) {
    final a = int.parse(x.group(1)!);
    final b = int.parse(x.group(2)!);
    d = dayFirst ? a : b;
    m = dayFirst ? b : a;
    y = int.parse(x.group(3)!);
  } else if (RegExp(r'^(\d{1,2})[-/ ]([a-z]{3})[a-z]*[-/ ,]+(\d{2}|\d{4})$').firstMatch(s) case final x?) {
    d = int.parse(x.group(1)!);
    m = _months.indexOf(x.group(2)!) + 1;
    y = int.parse(x.group(3)!);
  } else if (RegExp(r'^([a-z]{3})[a-z]* (\d{1,2}),? (\d{4})$').firstMatch(s) case final x?) {
    m = _months.indexOf(x.group(1)!) + 1;
    d = int.parse(x.group(2)!);
    y = int.parse(x.group(3)!);
  } else {
    return null;
  }
  if (y < 100) y += 2000;
  if (m < 1 || m > 12 || d < 1) return null;
  final last = DateTime.utc(y, m + 1, 0).day;
  if (d > last || y < 2000 || y > 2100) return null;
  return '$y-${m.toString().padLeft(2, '0')}-${d.toString().padLeft(2, '0')}';
}

/// Money out on this row in paise, -1 for money coming in, or null when there is no amount.
int? _amountOut(List<String> r, CsvMapping mapping) {
  String at(int c) => c >= 0 && c < r.length ? r[c] : '';
  if (mapping.amount >= 0) {
    final value = parseAmount(at(mapping.amount));
    if (value == null || value == 0) return null;
    if (!mapping.negativeIsOut) return value.abs();
    return value < 0 ? -value : -1;
  }
  final debit = parseAmount(at(mapping.debit));
  if (debit != null && debit != 0) return debit.abs();
  final credit = mapping.credit >= 0 ? parseAmount(at(mapping.credit)) : null;
  return credit != null && credit != 0 ? -1 : null;
}

/// The money-out lines the mapping finds. Money in is skipped, and so is anything unreadable.
ParsedStatement readLines(List<List<String>> rows, CsvMapping mapping) {
  final body = mapping.header ? rows.skip(1) : rows;
  final lines = <StatementLine>[];
  var skippedIn = 0;
  var unreadable = 0;
  for (final r in body) {
    final out = _amountOut(r, mapping);
    if (out == -1) {
      skippedIn++;
      continue;
    }
    String at(int c) => c >= 0 && c < r.length ? r[c] : '';
    final date = parseDate(at(mapping.date), mapping.dayFirst);
    var description = at(mapping.description).replaceAll(RegExp(r'\s+'), ' ').trim();
    if (description.length > 200) description = description.substring(0, 200);
    if (out == null || date == null || description.isEmpty) {
      unreadable++;
      continue;
    }
    lines.add((date: date, description: description, amountPaise: out));
  }
  return (lines: lines, skippedIn: skippedIn, unreadable: unreadable);
}
