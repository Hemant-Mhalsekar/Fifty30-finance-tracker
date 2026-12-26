import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';
import 'package:image_picker/image_picker.dart';
import 'package:speech_to_text/speech_recognition_error.dart';
import 'package:speech_to_text/speech_recognition_result.dart';
import 'package:speech_to_text/speech_to_text.dart';
import 'package:uuid/uuid.dart';

import '../core/dates.dart';
import '../core/heard.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../core/transcript.dart';
import '../data/api_exception.dart';
import '../data/models.dart';
import '../state/data.dart';
import '../state/device_prefs.dart';
import 'app_card.dart';

/// Smart add: paste a bank or UPI message, or type or say a quick line ("chai 40, uber 230
/// yesterday"). The server reads it into expenses, which are checked here and saved together.
/// Shown inside Add expense, and on its own screen for Share → Fifty30 ([text]) and the "Add by
/// voice" shortcut ([voice]: starts listening at once).
const _nothingHeard = "Didn't hear anything. Check the microphone isn't muted, then tap Speak and talk "
    'right after the beep.';

class SmartAddPanel extends ConsumerStatefulWidget {
  const SmartAddPanel({
    super.key,
    this.text,
    this.voice = false,
    this.scan = false,
    this.imagePath,
    required this.onFinished,
    this.onClose,
  });

  final String? text;
  final bool voice;

  /// Home's "Scan bill": asks for a photo (camera or gallery) as soon as the panel opens.
  final bool scan;

  /// A shared screenshot or photo (a JPEG file), read as soon as the panel opens.
  final String? imagePath;

  /// Everything was saved; [note] says so ("Saved 2 expenses.").
  final void Function(String note) onFinished;

  /// Back to the plain form (Add expense only).
  final VoidCallback? onClose;

  @override
  ConsumerState<SmartAddPanel> createState() => _SmartAddPanelState();
}

class _Row {
  _Row(SmartAddDraft d)
      : key = const Uuid().v4(),
        description = TextEditingController(text: d.description),
        amount = TextEditingController(text: _rupees(d.amountPaise)),
        date = d.expenseDate,
        categoryId = d.categoryId,
        usedAi = d.usedAi,
        method = d.paymentMethod,
        amounts = d.alternativeAmountPaise == null ? const [] : [d.alternativeAmountPaise!, d.amountPaise];

  final String key;
  final TextEditingController description;
  final TextEditingController amount;
  String date;
  String? categoryId;
  // Only for a category without a type (Other).
  BudgetType? type;
  final bool usedAi;

  /// Read from the text when it says ("via UPI"); the person can change it.
  PaymentMethod? method;

  /// Spoken "254 groceries" may have been "250 for groceries": both are offered.
  final List<int> amounts;
  String? error;

  static String _rupees(int paise) =>
      paise % 100 == 0 ? '${paise ~/ 100}' : '${paise ~/ 100}.${(paise % 100).toString().padLeft(2, '0')}';

  void dispose() {
    description.dispose();
    amount.dispose();
  }
}

class _SmartAddPanelState extends ConsumerState<SmartAddPanel> {
  final _text = TextEditingController();
  final _speech = SpeechToText();
  final _transcript = TranscriptBuilder();
  final List<_Row> _rows = [];
  bool _speechReady = false;
  bool _listening = false;

  /// Some of the text came from speech since it was last empty.
  bool _spoken = false;
  String? _locale;
  bool _phoneLocaleOnly = false;
  String _before = '';
  bool _reading = false;
  bool _saving = false;
  String? _message;
  String? _error;

  @override
  void initState() {
    super.initState();
    final shared = widget.text;
    if (shared != null && shared.trim().isNotEmpty) {
      _text.text = shared.trim();
      WidgetsBinding.instance.addPostFrameCallback((_) => _read());
    } else if (widget.voice) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _startListening());
    } else if (widget.scan) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _readPhoto());
    } else if (widget.imagePath case final path?) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _readImage(() => File(path).readAsBytes()));
    }
  }

  @override
  void dispose() {
    _speech.cancel();
    _text.dispose();
    for (final r in _rows) {
      r.dispose();
    }
    super.dispose();
  }

  // ---- reading ----

  // A bill or a payment screenshot: the picker shrinks it, the server's AI reads it, nothing is stored.
  Future<void> _readPhoto() async {
    if (_reading || _listening) return;
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera_outlined),
              title: const Text('Take a photo of a bill'),
              onTap: () => Navigator.of(context).pop(ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library_outlined),
              title: const Text('Choose a screenshot or photo'),
              onTap: () => Navigator.of(context).pop(ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null || !mounted) return;
    final XFile? picked;
    try {
      picked = await ImagePicker().pickImage(source: source, maxWidth: 1600, maxHeight: 1600, imageQuality: 82);
    } on Object {
      if (mounted) setState(() => _error = "Couldn't open the camera or photos. Check Fifty30's permissions.");
      return;
    }
    if (picked == null || !mounted) return;
    await _readImage(picked.readAsBytes);
  }

  Future<void> _readImage(Future<List<int>> Function() bytes) async {
    setState(() {
      _reading = true;
      _message = null;
      _error = null;
    });
    try {
      final result = await ref.read(repositoryProvider).readSmartAddImage(await bytes());
      if (!mounted) return;
      setState(() {
        for (final r in _rows) {
          r.dispose();
        }
        _rows
          ..clear()
          ..addAll(result.drafts.map(_Row.new));
        _message = result.message;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } on FileSystemException {
      if (mounted) setState(() => _error = "Couldn't open that picture. Try sharing it again.");
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  Future<void> _read() async {
    final text = _text.text.trim();
    if (text.isEmpty || _reading) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _reading = true;
      _message = null;
      _error = null;
    });
    try {
      final result = await ref.read(repositoryProvider).readSmartAdd(text, spoken: _spoken);
      if (!mounted) return;
      setState(() {
        for (final r in _rows) {
          r.dispose();
        }
        _rows
          ..clear()
          ..addAll(result.drafts.map(_Row.new));
        _message = result.message;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _reading = false);
    }
  }

  // ---- speaking ----

  /// Indian English when the phone's recognizer has it (it knows "Swiggy" and "₹"), else the
  /// phone's own language. Asking for a language the recognizer lacks makes it hear nothing.
  Future<String?> _pickLocale() async {
    try {
      final locales = _phoneLocaleOnly ? const <LocaleName>[] : await _speech.locales();
      for (final l in locales) {
        final id = l.localeId.replaceAll('-', '_').toLowerCase();
        if (id == 'en_in') return l.localeId;
      }
      return (await _speech.systemLocale())?.localeId;
    } catch (_) {
      return null;
    }
  }

  Future<void> _startListening() async {
    if (_listening) return;
    setState(() {
      _error = null;
      _message = null;
    });
    if (!_speechReady) {
      _speechReady = await _speech.initialize(onError: _onSpeechError, onStatus: _onSpeechStatus);
      if (!mounted) return;
      if (!_speechReady) {
        setState(() => _error = "Speech recognition isn't available. Allow the microphone for Fifty30 in Android "
            'settings, and check that Google speech services are installed.');
        return;
      }
    }
    _locale ??= await _pickLocale();
    if (!mounted) return;
    _before = _text.text.trim();
    _transcript.clear();
    setState(() => _listening = true);
    try {
      await _speech.listen(
        onResult: _onSpeechResult,
        listenOptions: SpeechListenOptions(
          listenMode: ListenMode.dictation,
          partialResults: true,
          cancelOnError: true,
          listenFor: const Duration(seconds: 45),
          // A short line: a few seconds of quiet means done.
          pauseFor: const Duration(seconds: 4),
          localeId: _locale,
        ),
      );
    } catch (_) {
      _finishListening(error: "Couldn't start listening. Try again.");
    }
  }

  void _onSpeechResult(SpeechRecognitionResult r) {
    if (!mounted) return;
    _spoken = true;
    // Of the recognizer's guesses, one that kept "250 for" beats "254".
    _transcript.add(pickHeard([for (final a in r.alternates) a.recognizedWords]), isFinal: r.finalResult);
    final spoken = _transcript.text.trim();
    setState(() => _text.text = _before.isEmpty ? spoken : '$_before, $spoken');
  }

  void _onSpeechStatus(String status) {
    if (status == SpeechToText.doneStatus && _listening) _finishListening();
  }

  void _onSpeechError(SpeechRecognitionError e) {
    if (!_listening) return;
    final m = e.errorMsg;
    if (m == 'error_no_match' || m == 'error_speech_timeout') {
      _finishListening(error: _nothingHeard);
    } else if (m == 'error_permission' || m == 'error_insufficient_permissions') {
      _finishListening(error: 'Fifty30 needs the microphone to listen. Allow it in Android settings and try again.');
    } else if (m == 'error_network' || m == 'error_network_timeout' || m == 'error_server' ||
        m == 'error_server_disconnected') {
      _finishListening(error: "Speech recognition couldn't reach Google. Check your connection and try again.");
    } else if (m.contains('language')) {
      // The recognizer lacks the language: next time use the phone's own.
      _locale = null;
      _phoneLocaleOnly = true;
      _finishListening(error: "This phone can't listen in that language yet. Tap Speak to try again.");
    } else if (m == 'error_busy' || m == 'error_recognizer_busy') {
      _finishListening(error: 'The microphone is busy. Close other apps that are listening and try again.');
    } else {
      // Any other error ends listening too, so the button never stays stuck on "Listening…".
      _finishListening(error: "Listening stopped. Tap Speak and try again.");
    }
  }

  Future<void> _stopListening() async {
    await _speech.stop();
    // The last words can arrive just after stopping.
    await Future<void>.delayed(const Duration(milliseconds: 400));
    _finishListening();
  }

  void _finishListening({String? error}) {
    if (!_listening || !mounted) return;
    _speech.cancel();
    _transcript.endSession();
    final spoken = _transcript.text.trim();
    setState(() {
      _listening = false;
      // Stopped with nothing heard: say so instead of quietly doing nothing.
      _error = error ?? (spoken.isEmpty ? _nothingHeard : null);
      if (spoken.isNotEmpty) _text.text = _before.isEmpty ? spoken : '$_before, $spoken';
    });
    // Hands-free: what was said is read straight away.
    if (error == null && spoken.isNotEmpty) _read();
  }

  // ---- saving ----

  Future<void> _saveAll(List<Category> categories) async {
    if (_saving) return;
    setState(() {
      _saving = true;
      _message = null;
    });
    final pending = ref.read(pendingProvider.notifier);
    var sent = 0;
    var waiting = 0;
    final done = <_Row>[];
    for (final row in _rows) {
      final amount = parseRupeesToPaise(row.amount.text);
      final category = categories.where((c) => c.id == row.categoryId).firstOrNull;
      final description = row.description.text.trim();
      final problem = amount == null
          ? 'Enter an amount'
          : category == null
              ? 'Choose a category'
              : category.type == null && row.type == null
                  ? 'Choose need, want or investment'
                  : description.isEmpty
                      ? 'Enter a description'
                      : null;
      if (problem != null || amount == null || category == null) {
        row.error = problem;
        continue;
      }
      try {
        final ok = await pending.add(
          NewExpense(
            amountPaise: amount,
            categoryId: category.id,
            description: description,
            expenseDate: row.date,
            type: category.type == null ? row.type : null,
            paymentMethod: row.method,
          ),
          category,
        );
        ok ? sent++ : waiting++;
        done.add(row);
      } on ApiException catch (e) {
        row.error = e.message;
      }
    }
    if (!mounted) return;
    setState(() {
      _saving = false;
      for (final r in done) {
        _rows.remove(r);
        r.dispose();
      }
    });
    if (done.isEmpty) return;
    savedFeedback(context, ref);
    refreshAll(ref);
    final saved = sent + waiting;
    final note = waiting == 0
        ? 'Saved $saved ${saved == 1 ? 'expense' : 'expenses'}.'
        : 'Saved $saved. $waiting will be sent when you are back online.';
    if (_rows.isEmpty) {
      _text.clear();
      _spoken = false;
      widget.onFinished(note);
    } else {
      setState(() => _message = note);
    }
  }

  Future<void> _pickDate(_Row row) async {
    final today = parseIsoDate(todayIst());
    final picked = await showDatePicker(
      context: context,
      firstDate: today.subtract(const Duration(days: 365)),
      lastDate: today,
      initialDate: parseIsoDate(row.date),
    );
    if (picked != null) setState(() => row.date = isoDate(DateTime.utc(picked.year, picked.month, picked.day)));
  }

  // ---- screen ----

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final categories = (ref.watch(categoriesProvider).value ?? const <Category>[]).where((c) => !c.archived).toList();
    final total = _rows.fold<int>(0, (t, r) => t + (parseRupeesToPaise(r.amount.text) ?? 0));

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
            Row(
              children: [
                Icon(Icons.auto_awesome, size: 20, color: p.needText),
                const SizedBox(width: 8),
                Expanded(child: Text('Smart add', style: Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700))),
                if (widget.onClose != null)
                  TextButton(onPressed: _listening ? null : widget.onClose, child: const Text('Use the form')),
              ],
            ),
            const SizedBox(height: 4),
            Text('Paste a bank or UPI message, type or say a quick line like "chai 40, uber 230 yesterday", '
                'or add a photo of a bill or a payment screenshot.',
                style: TextStyle(color: p.muted)),
            const SizedBox(height: 12),
            TextField(
              controller: _text,
              minLines: 3,
              maxLines: 6,
              maxLength: 1000,
              textCapitalization: TextCapitalization.sentences,
              decoration: fieldDecoration(context, 'Text to read', hint: 'Rs.450 debited from A/c XX1234 to VPA zomato@…'),
              onChanged: (v) => setState(() {
                if (v.trim().isEmpty) _spoken = false;
              }),
            ),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _reading ? null : (_listening ? _stopListening : _startListening),
                    icon: Icon(_listening ? Icons.stop_circle_outlined : Icons.mic_none),
                    label: Text(_listening ? 'Stop' : 'Speak'),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _reading || _listening ? null : _readPhoto,
                    icon: const Icon(Icons.photo_camera_outlined),
                    label: const Text('Photo'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _text.text.trim().isEmpty || _reading || _listening ? null : _read,
              child: Text(_reading ? 'Reading…' : 'Read'),
            ),
            if (_message != null) ...[
              const SizedBox(height: 12),
              Text(_message!, style: TextStyle(color: p.muted)),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              ErrorText(_error!),
            ],
            for (final row in _rows) ...[
              const SizedBox(height: 12),
              _draftCard(context, row, categories),
            ],
            if (_rows.isEmpty) ...[
              const SizedBox(height: 20),
              // The step after Smart add: no pasting at all.
              Center(
                child: TextButton.icon(
                  onPressed: () => context.push('/catch-payments'),
                  icon: const Icon(Icons.bolt_outlined, size: 18),
                  label: const Text('Catch payments automatically'),
                ),
              ),
            ],
            if (_rows.isNotEmpty) ...[
              const SizedBox(height: 16),
              FilledButton(
                onPressed: _saving ? null : () => _saveAll(categories),
                child: Text(_saving
                    ? 'Saving…'
                    : 'Save ${_rows.length == 1 ? 'it' : 'all ${_rows.length}'} (${formatPaise(total)})'),
              ),
            ],
      ],
    );
  }

  Widget _draftCard(BuildContext context, _Row row, List<Category> categories) {
    final p = Palette.of(context);
    final category = categories.where((c) => c.id == row.categoryId).firstOrNull;
    return Container(
      // Rows can be removed: each keeps its own fields.
      key: ValueKey(row.key),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(14), border: Border.all(color: p.border)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          // Description gets the whole width: it's what people check most.
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: row.description,
                  maxLength: 200,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: fieldDecoration(context, 'Description').copyWith(counterText: ''),
                  onChanged: (_) => setState(() => row.error = null),
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                icon: const Icon(Icons.delete_outline),
                onPressed: () => setState(() {
                  _rows.remove(row);
                  row.dispose();
                }),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 130,
                child: TextField(
                  controller: row.amount,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: fieldDecoration(context, 'Amount', prefixText: '₹ '),
                  onChanged: (_) => setState(() => row.error = null),
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: DropdownButtonFormField<String?>(
                  initialValue: category?.id,
                  isExpanded: true,
                  decoration: fieldDecoration(context, 'Category'),
                  hint: const Text('Choose'),
                  items: [
                    for (final c in categories)
                      DropdownMenuItem<String?>(value: c.id, child: Text(c.name, overflow: TextOverflow.ellipsis)),
                  ],
                  onChanged: (id) => setState(() {
                    row.categoryId = id;
                    row.error = null;
                  }),
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          DropdownButtonFormField<PaymentMethod?>(
            initialValue: row.method,
            isExpanded: true,
            decoration: fieldDecoration(context, 'Paid by (optional)'),
            items: [
              const DropdownMenuItem<PaymentMethod?>(value: null, child: Text('Not set')),
              for (final m in PaymentMethod.values) DropdownMenuItem<PaymentMethod?>(value: m, child: Text(m.label)),
            ],
            onChanged: (m) => setState(() => row.method = m),
          ),
          if (row.amounts.isNotEmpty) ...[
            const SizedBox(height: 10),
            // Speech can turn "250 for" into "254": the user says which.
            Semantics(
              container: true,
              label: 'Which amount did you say?',
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text('Which did you say?', style: TextStyle(color: p.muted)),
                  for (final paise in row.amounts)
                    ChoiceChip(
                      label: Text(formatPaise(paise)),
                      selected: parseRupeesToPaise(row.amount.text) == paise,
                      onSelected: (_) => setState(() {
                        row.amount.text = _Row._rupees(paise);
                        row.error = null;
                      }),
                    ),
                ],
              ),
            ),
          ],
          if (category != null && category.type == null) ...[
            const SizedBox(height: 10),
            DropdownButtonFormField<BudgetType?>(
              initialValue: row.type,
              decoration: fieldDecoration(context, 'Counts as'),
              hint: const Text('Need, want or investment?'),
              items: [for (final t in BudgetType.values) DropdownMenuItem<BudgetType?>(value: t, child: Text(t.label))],
              onChanged: (t) => setState(() {
                row.type = t;
                row.error = null;
              }),
            ),
          ],
          const SizedBox(height: 6),
          Row(
            children: [
              TextButton.icon(
                onPressed: () => _pickDate(row),
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(row.date == todayIst() ? 'Today' : formatDate(row.date)),
              ),
              const Spacer(),
              if (row.usedAi) Text('Read with AI: check it', style: TextStyle(color: p.muted, fontSize: 12)),
            ],
          ),
          if (row.error != null) ErrorText(row.error!),
        ],
      ),
    );
  }
}
