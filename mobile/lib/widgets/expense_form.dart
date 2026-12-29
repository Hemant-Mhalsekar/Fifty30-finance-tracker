import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';

import '../core/dates.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../data/api_exception.dart';
import '../data/models.dart';
import 'app_card.dart';
import 'type_style.dart';

const _maxAmountPaise = 10000000000;

/// Amount, category, description and date, for adding and editing. The same rules as the server
/// (which checks them again): an amount up to ₹10,00,00,000, a description of 1 to 200 characters,
/// a date that is not in the future, and a type only for a category without one (Other).
class ExpenseForm extends StatefulWidget {
  const ExpenseForm({
    super.key,
    required this.categories,
    required this.submitLabel,
    required this.onSubmit,
    this.initial,
    this.resetAfterSubmit = false,
    this.sideAction,
    this.accounts = const [],
  });

  final List<Category> categories;
  final String submitLabel;

  /// Returns a line to show after saving (or null). Throws ApiException to show its message.
  final Future<String?> Function(NewExpense expense, Category category) onSubmit;
  final Expense? initial;

  /// Add expense keeps the category and date for the next one and clears the rest.
  final bool resetAfterSubmit;

  /// A second button beside Save (Add expense puts Smart add there).
  final Widget? sideAction;

  /// Net worth accounts it can be paid from ("Paid from"); hidden when there are none.
  final List<Account> accounts;

  @override
  State<ExpenseForm> createState() => _ExpenseFormState();
}

class _ExpenseFormState extends State<ExpenseForm> {
  late final TextEditingController _amount;
  late final TextEditingController _description;
  late String _date;
  String? _categoryId;
  BudgetType? _type;
  // Optional; kept after saving in add mode, since people mostly pay the same way.
  PaymentMethod? _method;
  // Net worth: the account it came out of; kept after saving, like the payment method.
  String? _accountId;
  bool _busy = false;
  String? _error;
  String? _status;

  @override
  void initState() {
    super.initState();
    final e = widget.initial;
    _amount = TextEditingController(text: e == null ? '' : _plain(e.amountPaise));
    _description = TextEditingController(text: e?.description ?? '');
    _date = e?.expenseDate ?? todayIst();
    _categoryId = e?.categoryId;
    _type = e?.type;
    _method = e?.paymentMethod;
    _accountId = e?.accountId;
  }

  @override
  void dispose() {
    _amount.dispose();
    _description.dispose();
    super.dispose();
  }

  static String _plain(int paise) {
    final rupees = paise ~/ 100;
    final fraction = paise % 100;
    return fraction == 0 ? '$rupees' : '$rupees.${fraction.toString().padLeft(2, '0')}';
  }

  Category? get _category {
    for (final c in widget.categories) {
      if (c.id == _categoryId) return c;
    }
    return null;
  }

  Future<void> _pickDate() async {
    final today = parseIsoDate(todayIst());
    final picked = await showDatePicker(
      context: context,
      initialDate: parseIsoDate(_date),
      firstDate: DateTime.utc(2000),
      lastDate: today,
    );
    if (picked != null) setState(() => _date = isoDate(DateTime.utc(picked.year, picked.month, picked.day)));
  }

  Future<void> _submit() async {
    if (_busy) return;
    final amount = parseRupeesToPaise(_amount.text);
    final description = _description.text.trim();
    final category = _category;
    String? problem;
    if (amount == null || amount < 1 || amount > _maxAmountPaise) {
      problem = 'Enter an amount between ₹0.01 and ₹10,00,00,000, with at most 2 decimals';
    } else if (category == null) {
      problem = 'Choose a category';
    } else if (category.type == null && _type == null) {
      problem = 'Choose whether this is a need, a want or an investment';
    } else if (description.isEmpty) {
      problem = 'Enter a description';
    } else if (description.length > 200) {
      problem = 'Description must be at most 200 characters';
    }
    if (problem != null) {
      setState(() {
        _error = problem;
        _status = null;
      });
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _status = null;
    });
    final expense = NewExpense(
      amountPaise: amount!,
      categoryId: category!.id,
      description: description,
      expenseDate: _date,
      type: category.type == null ? _type : null,
      paymentMethod: _method,
      // Kept as it was when the accounts haven't loaded (or failed to): saving an edit never drops
      // the link by accident. The server refuses an account that isn't yours.
      accountId: widget.accounts.isEmpty || widget.accounts.any((a) => a.id == _accountId) ? _accountId : null,
    );
    try {
      final status = await widget.onSubmit(expense, category);
      if (!mounted) return;
      setState(() {
        _status = status;
        if (widget.resetAfterSubmit) {
          _amount.clear();
          _description.clear();
        }
      });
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
    final category = _category;
    final isToday = _date == todayIst();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _amount,
          autofocus: widget.initial == null,
          style: text.headlineMedium?.copyWith(fontWeight: FontWeight.w800),
          decoration: fieldDecoration(context, 'Amount', prefixText: '₹ '),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]'))],
        ),
        const SizedBox(height: 16),
        Text('Category', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final c in widget.categories)
              ChoiceChip(
                label: Text(c.emoji == null ? c.name : '${c.emoji} ${c.name}'),
                selected: c.id == _categoryId,
                showCheckmark: false,
                onSelected: (_) => setState(() {
                  _categoryId = c.id;
                  if (c.type != null) _type = null;
                }),
              ),
          ],
        ),
        if (category != null) ...[
          const SizedBox(height: 8),
          if (category.type == null)
            SegmentedButton<BudgetType>(
              segments: [
                for (final t in BudgetType.values) ButtonSegment(value: t, label: Text(t.label)),
              ],
              selected: {?_type},
              emptySelectionAllowed: true,
              showSelectedIcon: false,
              onSelectionChanged: (selection) => setState(() => _type = selection.isEmpty ? null : selection.first),
            )
          else
            Text('Counts toward ${category.type!.label}',
                style: TextStyle(color: typeStyle(context, category.type!).text, fontWeight: FontWeight.w600)),
        ],
        const SizedBox(height: 16),
        TextField(
          controller: _description,
          decoration: fieldDecoration(context, 'Description', hint: 'What was it for?'),
          textCapitalization: TextCapitalization.sentences,
          maxLength: 200,
          textInputAction: TextInputAction.done,
          onSubmitted: (_) => _submit(),
        ),
        const SizedBox(height: 4),
        OutlinedButton.icon(
          onPressed: _busy ? null : _pickDate,
          icon: const Icon(Icons.event_outlined),
          label: Text(isToday ? 'Today, ${formatDate(_date)}' : formatDate(_date)),
        ),
        const SizedBox(height: 12),
        Text('Paid by (optional)', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final m in PaymentMethod.values)
              ChoiceChip(
                label: Text(m.label),
                selected: _method == m,
                showCheckmark: false,
                // Tapping the chosen one again clears it.
                onSelected: (_) => setState(() => _method = _method == m ? null : m),
              ),
          ],
        ),
        if (widget.accounts.any((a) => !a.kind.owed || a.kind == AccountKind.creditCard)) ...[
          const SizedBox(height: 12),
          Text('Paid from (optional)', style: text.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
          const SizedBox(height: 8),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              // Loans aren't paid from; cards and everything you have are.
              for (final a in widget.accounts)
                if (!a.kind.owed || a.kind == AccountKind.creditCard)
                  ChoiceChip(
                    label: Text(a.name),
                    selected: _accountId == a.id,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _accountId = _accountId == a.id ? null : a.id),
                  ),
            ],
          ),
        ],
        if (_error != null) ...[const SizedBox(height: 12), ErrorText(_error!)],
        if (_status != null) ...[
          const SizedBox(height: 12),
          Semantics(
            liveRegion: true,
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                // A small tick that pops in when the expense is saved.
                TweenAnimationBuilder<double>(
                  key: ValueKey(_status),
                  tween: Tween<double>(begin: 0.3, end: 1.0),
                  duration: const Duration(milliseconds: 380),
                  curve: Curves.elasticOut,
                  builder: (context, t, child) => Transform.scale(scale: t, child: child),
                  child: Icon(Icons.check_circle, color: p.success, size: 20),
                ),
                const SizedBox(width: 8),
                Expanded(child: Text(_status!, style: TextStyle(color: p.success, fontWeight: FontWeight.w600))),
              ],
            ),
          ),
        ],
        const SizedBox(height: 16),
        if (widget.sideAction == null)
          FilledButton(
            onPressed: _busy ? null : _submit,
            child: Text(_busy ? 'Saving…' : widget.submitLabel),
          )
        else
          Row(
            children: [
              Expanded(child: widget.sideAction!),
              const SizedBox(width: 10),
              Expanded(
                child: FilledButton(
                  onPressed: _busy ? null : _submit,
                  child: Text(_busy ? 'Saving…' : widget.submitLabel),
                ),
              ),
            ],
          ),
      ],
    );
  }
}
