/// Builds one transcript from Android speech recognition results.
///
/// Android reports speech a phrase at a time. Each result holds the current phrase so far (it
/// grows and gets corrected as you talk). After a pause it starts a new phrase, and the next
/// result holds ONLY the new words; the listening session may also end and be restarted.
/// Showing just the latest result is what made earlier words disappear after a pause, so this
/// keeps every finished phrase and only replaces the one still being spoken.
class TranscriptBuilder {
  /// Phrases that are finished (from this listening session and earlier ones).
  final List<String> _done = [];

  /// Phrases finished in the current session only, so a final result that repeats the whole
  /// session can replace them instead of doubling them.
  int _sessionStart = 0;

  /// The phrase still being spoken.
  String _live = '';

  /// Everything so far, finished phrases first.
  String get text => [..._done, _live].where((s) => s.isNotEmpty).join(' ');

  /// Finished phrases only (the live one is shown differently while talking).
  String get finished => _done.join(' ');
  String get live => _live;
  bool get isEmpty => text.isEmpty;

  static List<String> _words(String s) => s.toLowerCase().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();

  /// When the last result arrived, to tell a pause from a quick correction.
  DateTime? _lastAt;

  /// A gap this long between results means the speaker paused.
  static const pause = Duration(milliseconds: 900);

  /// True when [next] starts a new phrase rather than continuing or correcting [prev].
  /// Android keeps the start of a phrase stable once a couple of words are in, so a different
  /// first word means the phrase restarted. With one word ("chai", pause, "40") the first word
  /// can still be corrected, so a pause before [next] is what tells them apart.
  static bool startsNewPhrase(String prev, String next, {bool afterPause = false}) {
    final a = _words(prev);
    final b = _words(next);
    if (a.isEmpty || b.isEmpty) return false;
    if (a.first == b.first) {
      // Same first word: a continuation, unless it can't be one ("chai 40", pause, "chai 20").
      return afterPause && b.length <= a.length && !_startsWith(a, b);
    }
    if (a.length >= 2) return true;
    return afterPause;
  }

  static bool _startsWith(List<String> list, List<String> prefix) {
    if (prefix.length > list.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (list[i] != prefix[i]) return false;
    }
    return true;
  }

  /// A result for the current session: the phrase so far, or (final) the finished phrase.
  /// [at] is when it arrived (now by default; tests pass it).
  void add(String words, {required bool isFinal, DateTime? at}) {
    final now = at ?? DateTime.now();
    final afterPause = _lastAt != null && now.difference(_lastAt!) >= pause;
    _lastAt = now;
    final w = words.trim();
    if (w.isEmpty) return;
    // A result from the session that just ended can arrive after the next one starts: skip repeats.
    if (_live.isEmpty && _done.isNotEmpty && _done.last.toLowerCase() == w.toLowerCase()) return;
    if (isFinal) {
      // Some phones send the whole session as the final result: replace this session's phrases.
      final session = [..._done.sublist(_sessionStart), _live].where((x) => x.isNotEmpty).join(' ');
      if (session.isNotEmpty && w.toLowerCase().startsWith(session.toLowerCase())) {
        _done.removeRange(_sessionStart, _done.length);
        _live = w;
        return;
      }
    }
    // A new phrase never replaces the one before it: that one is finished, so keep it.
    if (_live.isNotEmpty && startsNewPhrase(_live, w, afterPause: afterPause)) _done.add(_live);
    _live = w;
  }

  /// The session ended (after a pause or Stop): keep the last phrase.
  void endSession() {
    if (_live.isNotEmpty) _done.add(_live);
    _live = '';
    _sessionStart = _done.length;
  }

  void clear() {
    _lastAt = null;
    _done.clear();
    _live = '';
    _sessionStart = 0;
  }
}
