import 'package:fifty30/core/transcript.dart';
import 'package:flutter_test/flutter_test.dart';

// Android sends speech a phrase at a time; earlier phrases must stay, repeats must not double.
void main() {
  test('keeps finished phrases when a new one starts', () {
    final t = TranscriptBuilder()
      ..add('chai', isFinal: false)
      ..add('chai 40', isFinal: false)
      ..add('uber', isFinal: false)
      ..add('uber 230 yesterday', isFinal: true);
    expect(t.text, 'chai 40 uber 230 yesterday');
  });

  test('a final result that repeats the whole session replaces it', () {
    final t = TranscriptBuilder()
      ..add('chai 40', isFinal: false)
      ..endSession()
      ..add('uber 230', isFinal: false)
      ..add('uber 230 yesterday', isFinal: true);
    t.endSession();
    expect(t.text, 'chai 40 uber 230 yesterday');
  });

  test('a late repeat from the last session is skipped', () {
    final t = TranscriptBuilder()
      ..add('chai 40', isFinal: true)
      ..endSession()
      ..add('chai 40', isFinal: true);
    expect(t.text, 'chai 40');
  });

  // The bug: "I paid for", pause, "chai 40 rupees" lost "I paid for".
  test('a final result after a pause keeps the phrase before it', () {
    final t0 = DateTime(2026, 12, 22, 10);
    final t = TranscriptBuilder()
      ..add('I', isFinal: false, at: t0)
      ..add('I paid', isFinal: false, at: t0.add(const Duration(milliseconds: 300)))
      ..add('I paid for', isFinal: false, at: t0.add(const Duration(milliseconds: 600)))
      ..add('chai 40 rupees', isFinal: true, at: t0.add(const Duration(seconds: 3)));
    expect(t.text, 'I paid for chai 40 rupees');
  });

  test('one word, a pause, then the next word: both stay', () {
    final t0 = DateTime(2026, 12, 22, 10);
    final t = TranscriptBuilder()
      ..add('chai', isFinal: false, at: t0)
      ..add('40', isFinal: false, at: t0.add(const Duration(seconds: 2)))
      ..add('40 rupees', isFinal: false, at: t0.add(const Duration(milliseconds: 2300)));
    expect(t.text, 'chai 40 rupees');
  });

  test('a quick correction of one word still replaces it', () {
    final t0 = DateTime(2026, 12, 22, 10);
    final t = TranscriptBuilder()
      ..add('try', isFinal: false, at: t0)
      ..add('chai', isFinal: false, at: t0.add(const Duration(milliseconds: 200)))
      ..add('chai 40', isFinal: false, at: t0.add(const Duration(milliseconds: 500)));
    expect(t.text, 'chai 40');
  });

  test('the same phrase growing after a pause is not doubled', () {
    final t0 = DateTime(2026, 12, 22, 10);
    final t = TranscriptBuilder()
      ..add('chai 40', isFinal: false, at: t0)
      ..add('chai 40 rupees', isFinal: true, at: t0.add(const Duration(seconds: 2)));
    expect(t.text, 'chai 40 rupees');
  });
}
