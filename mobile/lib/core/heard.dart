/// Speech recognition hears "two fifty for groceries" as "254 groceries" ("for" became the 4), and
/// "500 to Rahul" as "5002 Rahul". It also returns its other guesses, so a guess without that
/// pattern is preferred when there is one.
library;

final _swallowed = RegExp(
  r'\b\d+[42]\s+(?!(?:rs|inr|rupees?|bucks|only|for|to|too|and|yesterday|today|at|on|in|each|per)\b)\p{L}',
  caseSensitive: false,
  unicode: true,
);

/// An amount of 2+ digits ending in 4 or 2 with a word straight after it, and no "for" or "to".
bool maySwallowForOrTo(String text) => _swallowed.hasMatch(text);

/// The best of the recognizer's guesses (most likely first): the first one, unless it may have
/// swallowed a "for" or "to" and another guess with an amount doesn't.
String pickHeard(List<String> guesses) {
  if (guesses.isEmpty) return '';
  final first = guesses.first;
  if (!maySwallowForOrTo(first)) return first;
  for (final g in guesses.skip(1)) {
    if (RegExp(r'\d').hasMatch(g) && !maySwallowForOrTo(g)) return g;
  }
  return first;
}
