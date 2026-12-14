import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/money.dart';
import '../../core/theme.dart';
import '../../data/api_exception.dart';
import '../../data/models.dart';
import '../../state/providers.dart';
import '../../state/session.dart';
import '../../widgets/app_card.dart';

const _minSalaryPaise = 100;
const _maxSalaryPaise = 1000000000;

/// First-time setup: take-home salary, pay day and the split. Default categories are created
/// by the server.
class OnboardingScreen extends ConsumerStatefulWidget {
  const OnboardingScreen({super.key});

  @override
  ConsumerState<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends ConsumerState<OnboardingScreen> {
  final _salary = TextEditingController();
  int? _payDay;
  SplitPreset _split = SplitPreset.balanced;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _salary.addListener(() => setState(() {}));
  }

  @override
  void dispose() {
    _salary.dispose();
    super.dispose();
  }

  int? get _salaryPaise {
    final paise = parseRupeesToPaise(_salary.text);
    return paise != null && paise >= _minSalaryPaise && paise <= _maxSalaryPaise ? paise : null;
  }

  Future<void> _submit() async {
    if (_busy) return;
    final salary = _salaryPaise;
    if (salary == null) {
      setState(() => _error = 'Enter a salary between ₹1 and ₹1,00,00,000, with at most 2 decimals');
      return;
    }
    if (_payDay == null) {
      setState(() => _error = 'Choose your pay day');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await ref.read(apiClientProvider).post('/api/onboarding', {
        'salaryPaise': salary,
        'payDay': _payDay,
        'split': _split.apiName,
      });
      await ref.read(sessionProvider.notifier).reload();
    } on ApiException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    final text = Theme.of(context).textTheme;
    final salary = _salaryPaise;
    final preview = salary == null ? null : splitBudget(salary, needsPct: _split.needs, wantsPct: _split.wants);

    return Scaffold(
      appBar: AppBar(
        title: const Text('Set up your budget'),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => ref.read(sessionProvider.notifier).logout(),
            child: const Text('Log out'),
          ),
        ],
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
          children: [
            Text('Fifty30 splits each pay cycle into needs, wants and savings. You can change all of this later.',
                style: TextStyle(color: p.muted)),
            const SizedBox(height: 20),
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  TextField(
                    controller: _salary,
                    decoration: fieldDecoration(context, 'Monthly take-home salary', prefixText: '₹ '),
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
                  ),
                  const SizedBox(height: 14),
                  DropdownButtonFormField<int>(
                    initialValue: _payDay,
                    decoration: fieldDecoration(context, 'Pay day',
                        helper: 'The day your salary arrives. 29–31 fall on the last day of shorter months.'),
                    items: [
                      for (var day = 1; day <= 31; day++) DropdownMenuItem(value: day, child: Text('$day')),
                    ],
                    onChanged: (day) => setState(() => _payDay = day),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Text('Your split', style: text.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 8),
            for (final option in SplitPreset.values) ...[
              _SplitOption(
                option: option,
                selected: option == _split,
                onTap: () => setState(() => _split = option),
              ),
              const SizedBox(height: 8),
            ],
            if (preview != null) ...[
              const SizedBox(height: 8),
              AppCard(
                child: Column(
                  children: [
                    _PreviewRow(label: 'Needs (${_split.needs}%)', paise: preview.needs, color: p.need),
                    _PreviewRow(label: 'Wants (${_split.wants}%)', paise: preview.wants, color: p.want),
                    _PreviewRow(label: 'Savings (${_split.savings}%)', paise: preview.savings, color: p.save),
                  ],
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 16),
              ErrorText(_error!),
            ],
            const SizedBox(height: 20),
            FilledButton(
              onPressed: _busy ? null : _submit,
              child: Text(_busy ? 'Saving…' : 'Start tracking'),
            ),
          ],
        ),
      ),
    );
  }
}

class _SplitOption extends StatelessWidget {
  const _SplitOption({required this.option, required this.selected, required this.onTap});

  final SplitPreset option;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final p = Palette.of(context);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: p.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(16),
          side: BorderSide(color: selected ? p.text : p.border, width: selected ? 2 : 1),
        ),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
            child: Row(
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(option.label, style: const TextStyle(fontWeight: FontWeight.w700)),
                      const SizedBox(height: 2),
                      Text(option.description, style: TextStyle(color: p.muted, fontSize: 13)),
                    ],
                  ),
                ),
                const SizedBox(width: 12),
                Text(option.ratio, style: const TextStyle(fontWeight: FontWeight.w700)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _PreviewRow extends StatelessWidget {
  const _PreviewRow({required this.label, required this.paise, required this.color});

  final String label;
  final int paise;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Container(width: 10, height: 10, decoration: BoxDecoration(color: color, shape: BoxShape.circle)),
          const SizedBox(width: 10),
          Expanded(child: Text(label)),
          Text(formatPaiseShort(paise), style: const TextStyle(fontWeight: FontWeight.w700)),
        ],
      ),
    );
  }
}
