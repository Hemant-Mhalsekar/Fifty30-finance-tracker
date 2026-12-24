// All amounts are integer paise (1 rupee = 100 paise), matching the API. Text is converted
// to paise by string handling, never through floating point, so "0.1" is exactly 10 paise.

final _rupeesPattern = RegExp(r'^(\d+)(?:\.(\d{1,2}))?$');

/// Parses what the user typed in rupees ("1,23,456.7", "500", "₹ 99.99") into paise.
/// Returns null for anything that is not a non-negative amount with at most 2 decimals.
int? parseRupeesToPaise(String text) {
  final cleaned = text.replaceAll(RegExp(r'[\s,₹]'), '');
  final match = _rupeesPattern.firstMatch(cleaned);
  if (match == null) return null;
  final rupees = match.group(1)!.replaceFirst(RegExp(r'^0+(?=\d)'), '');
  final fraction = (match.group(2) ?? '').padRight(2, '0');
  // Every API limit is far below this; longer input is a typo.
  if (rupees.length > 13) return null;
  return int.parse(rupees + fraction);
}

/// Indian digit grouping: 1234567 -> "12,34,567".
String groupIndian(int value) {
  final digits = value.toString();
  if (digits.length <= 3) return digits;
  final last3 = digits.substring(digits.length - 3);
  var rest = digits.substring(0, digits.length - 3);
  final parts = <String>[];
  while (rest.length > 2) {
    parts.insert(0, rest.substring(rest.length - 2));
    rest = rest.substring(0, rest.length - 2);
  }
  if (rest.isNotEmpty) parts.insert(0, rest);
  return '${parts.join(',')},$last3';
}

/// "Hide amounts" (set from the phone's saved choice): every amount shows as [hiddenAmount].
bool amountsHidden = false;

const hiddenAmount = '₹••••';

/// Text from the server (AI lines, answers) with its amounts hidden while "Hide amounts" is on.
String maskAmounts(String text) => amountsHidden
    ? text.replaceAll(RegExp(r'[−-]?₹\s?[\d,]+(?:\.\d+)?(?:\s?(?:k|L|Cr)\b)?'), hiddenAmount)
    : text;

/// 12345678 -> "₹1,23,456.78", -500 -> "-₹5.00".
String formatPaise(int paise) {
  if (amountsHidden) return hiddenAmount;
  final sign = paise < 0 ? '-' : '';
  final abs = paise.abs();
  return '$sign₹${groupIndian(abs ~/ 100)}.${(abs % 100).toString().padLeft(2, '0')}';
}

/// Like formatPaise without ".00" on whole rupees: 2500000 -> "₹25,000".
String formatPaiseShort(int paise) {
  if (amountsHidden) return hiddenAmount;
  final full = formatPaise(paise);
  return paise % 100 == 0 ? full.substring(0, full.length - 3) : full;
}

/// The split exactly as the backend computes it: floor for needs and wants, the rest saved.
({int needs, int wants, int savings}) splitBudget(int amountPaise, {int needsPct = 50, int wantsPct = 30}) {
  final needs = amountPaise * needsPct ~/ 100;
  final wants = amountPaise * wantsPct ~/ 100;
  return (needs: needs, wants: wants, savings: amountPaise - needs - wants);
}

/// "₹12k", "₹1.5L", "₹2Cr": a short amount for the top of a chart column, like the website.
String formatPaiseCompact(int paise) {
  if (amountsHidden) return '₹••';
  final sign = paise < 0 ? '−' : '';
  final rupees = paise.abs() / 100;
  String unit(double value, String suffix) {
    final rounded = value >= 10 ? value.round().toString() : _trimZero((value * 10).round() / 10);
    return '$sign₹$rounded$suffix';
  }

  if (rupees >= 10000000) return unit(rupees / 10000000, 'Cr');
  if (rupees >= 100000) return unit(rupees / 100000, 'L');
  if (rupees >= 1000) return unit(rupees / 1000, 'k');
  return '$sign₹${rupees.round()}';
}

String _trimZero(double value) => value == value.roundToDouble() ? value.toInt().toString() : value.toString();
