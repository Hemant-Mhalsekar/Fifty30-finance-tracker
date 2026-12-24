import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';

import '../core/heard.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../data/api_exception.dart';
import '../data/models.dart';
import '../state/data.dart';
import 'app_card.dart';

const _examples = ['How much did I spend on Swiggy this month?', 'Where did my money go last month?'];

/// Ask Fifty30: a question in plain words (typed or said). The AI only turns it into a search;
/// Fifty30 adds up the expenses and writes the answer. Pops with the filter when the person taps
/// "Show these expenses".
class AskSheet extends ConsumerStatefulWidget {
  const AskSheet({super.key});

  @override
  ConsumerState<AskSheet> createState() => _AskSheetState();
}

class _AskSheetState extends ConsumerState<AskSheet> {
  final _question = TextEditingController();
  final _speech = SpeechToText();
  bool _speechReady = false;
  bool _listening = false;
  bool _asking = false;
  AskResult? _result;
  String? _error;

  @override
  void dispose() {
    _speech.cancel();
    _question.dispose();
    super.dispose();
  }

  Future<void> _ask([String? text]) async {
    final question = (text ?? _question.text).trim();
    if (question.isEmpty || _asking) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _asking = true;
      _error = null;
    });
    try {
      final result = await ref.read(repositoryProvider).ask(question);
      if (mounted) setState(() => _result = result);
    } on ApiException catch (e) {
      if (mounted) {
        setState(() {
          _result = null;
          _error = e.message;
        });
      }
    } finally {
      if (mounted) setState(() => _asking = false);
    }
  }

  Future<void> _toggleMic() async {
    if (_listening) {
      await _speech.stop();
      return;
    }
    setState(() => _error = null);
    if (!_speechReady) {
      _speechReady = await _speech.initialize(
        onStatus: (status) {
          if (status == SpeechToText.doneStatus && _listening && mounted) {
            setState(() => _listening = false);
            _ask();
          }
        },
        onError: (e) {
          if (mounted) {
            setState(() {
              _listening = false;
              _error = "Didn't catch that. Tap the mic and try again.";
            });
          }
        },
      );
      if (!mounted) return;
      if (!_speechReady) {
        setState(() => _error = "Speech recognition isn't available on this phone.");
        return;
      }
    }
    setState(() => _listening = true);
    await _speech.listen(
      onResult: (SpeechRecognitionResult r) {
        if (mounted) setState(() => _question.text = pickHeard([for (final a in r.alternates) a.recognizedWords]));
      },
      listenOptions: SpeechListenOptions(
        listenMode: ListenMode.dictation,
        partialResults: true,
        cancelOnError: true,
        listenFor: const Duration(seconds: 20),
        pauseFor: const Duration(seconds: 3),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final result = _result;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 20, color: p.needText),
                const SizedBox(width: 8),
                Text('Ask Fifty30', style: text.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
              ],
            ),
            const SizedBox(height: 4),
            Text('Ask about your spending in plain words. Fifty30 does the maths.', style: TextStyle(color: p.muted)),
            const SizedBox(height: 12),
            TextField(
              controller: _question,
              maxLength: 300,
              textCapitalization: TextCapitalization.sentences,
              textInputAction: TextInputAction.search,
              decoration: fieldDecoration(context, 'Your question', hint: _examples.first).copyWith(
                suffixIcon: IconButton(
                  tooltip: _listening ? 'Stop listening' : 'Ask by voice',
                  icon: Icon(_listening ? Icons.stop_circle_outlined : Icons.mic_none),
                  onPressed: _asking ? null : _toggleMic,
                ),
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _ask(),
            ),
            FilledButton(
              onPressed: _question.text.trim().isEmpty || _asking || _listening ? null : _ask,
              child: Text(_asking ? 'Asking…' : (_listening ? 'Listening…' : 'Ask')),
            ),
            if (result == null && _error == null) ...[
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final example in _examples)
                    ActionChip(
                      label: Text(example),
                      onPressed: _asking
                          ? null
                          : () {
                              _question.text = example;
                              _ask(example);
                            },
                    ),
                ],
              ),
            ],
            if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
            if (result != null) ...[
              const SizedBox(height: 16),
              Semantics(
                liveRegion: true,
                child: Text(
                  maskAmounts(result.answer ?? result.message ?? ''),
                  style: result.answer == null
                      ? TextStyle(color: p.muted)
                      : text.titleMedium?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              for (final part in result.breakdown)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Row(
                    children: [
                      Expanded(child: Text(part.label)),
                      Text(formatPaise(part.totalPaise), style: const TextStyle(fontWeight: FontWeight.w600)),
                    ],
                  ),
                ),
              if (result.filter != null && result.count > 0) ...[
                const SizedBox(height: 12),
                OutlinedButton(
                  onPressed: () => Navigator.of(context).pop(result.filter),
                  child: const Text('Show these expenses'),
                ),
              ],
            ],
          ],
        ),
      ),
    );
  }
}
