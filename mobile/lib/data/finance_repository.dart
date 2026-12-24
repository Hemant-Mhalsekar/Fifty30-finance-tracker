import 'dart:typed_data';

import 'api_client.dart';
import 'models.dart';

/// The API calls behind the screens.
class FinanceRepository {
  FinanceRepository(this._api);

  final ApiClient _api;

  Future<CycleReport> currentReport() async =>
      CycleReport.fromJson(await _api.get('/api/cycles/current/report') as Map<String, dynamic>);

  Future<List<Category>> categories() async => [
        for (final item in await _api.get('/api/categories') as List<dynamic>)
          Category.fromJson(item as Map<String, dynamic>),
      ];

  /// The expenses matching [filter] as a CSV file (UTF-8, oldest first), as the website downloads it.
  Future<Uint8List> exportExpenses(ExpenseFilter filter) {
    final query = filter.toQuery();
    return _api.getBytes('/api/expenses/export${query.isEmpty ? '' : '?$query'}');
  }

  Future<ExpensePage> expenses({int page = 0, int size = 20, ExpenseFilter filter = const ExpenseFilter()}) async {
    final query = filter.toQuery();
    return ExpensePage.fromJson(
        await _api.get('/api/expenses?page=$page&size=$size${query.isEmpty ? '' : '&$query'}') as Map<String, dynamic>);
  }

  Future<Expense> createExpense(NewExpense expense, {String? clientId}) async =>
      Expense.fromJson(await _api.post('/api/expenses', expense.toJson(clientId: clientId)) as Map<String, dynamic>);

  Future<Expense> updateExpense(String id, NewExpense expense) async =>
      Expense.fromJson(await _api.put('/api/expenses/${Uri.encodeComponent(id)}', expense.toJson()) as Map<String, dynamic>);

  Future<void> deleteExpense(String id) async {
    await _api.delete('/api/expenses/${Uri.encodeComponent(id)}');
  }

  Future<List<RecurringExpense>> recurring() async => [
        for (final item in await _api.get('/api/recurring-expenses') as List<dynamic>)
          RecurringExpense.fromJson(item as Map<String, dynamic>),
      ];

  /// Logs the payment for dueDate. dueDate guards against adding it twice (409 if already handled).
  Future<void> confirmRecurring(RecurringExpense item) async {
    await _api.post('/api/recurring-expenses/${Uri.encodeComponent(item.id)}/confirm',
        {'dueDate': item.nextDueDate, 'amountPaise': item.amountPaise});
  }

  Future<void> skipRecurring(RecurringExpense item) async {
    await _api.post('/api/recurring-expenses/${Uri.encodeComponent(item.id)}/skip', {'dueDate': item.nextDueDate});
  }

  /// "No, same as before" for a new cycle's salary question.
  Future<void> confirmSalary() async {
    await _api.post('/api/cycles/current/salary/confirm', <String, dynamic>{});
  }

  Future<void> changeSalary(int salaryPaise) async {
    await _api.put('/api/cycles/current/salary', {'salaryPaise': salaryPaise});
  }

  // ---- recurring payments ----

  Future<RecurringExpense> createRecurring(RecurringInput input) async => RecurringExpense.fromJson(
      await _api.post('/api/recurring-expenses', input.toJson()) as Map<String, dynamic>);

  /// A full replace, plus paused.
  Future<RecurringExpense> updateRecurring(String id, RecurringInput input, {required bool paused}) async =>
      RecurringExpense.fromJson(await _api.put(
          '/api/recurring-expenses/${Uri.encodeComponent(id)}', input.toJson(paused: paused)) as Map<String, dynamic>);

  /// Expenses it already logged stay.
  /// Payments that look monthly, biggest first.
  Future<List<RecurringSuggestion>> recurringSuggestions() async => [
        for (final item in await _api.get('/api/recurring-expenses/suggestions') as List<dynamic>)
          RecurringSuggestion.fromJson(item as Map<String, dynamic>),
      ];

  /// "Not a recurring payment": never suggested again.
  Future<void> dismissRecurringSuggestion(String description) async {
    await _api.post('/api/recurring-expenses/suggestions/dismiss', {'description': description});
  }

  /// Smart add from a photo of a bill or a payment screenshot (already shrunk by the picker).
  Future<SmartAddResult> readSmartAddImage(List<int> image) async => SmartAddResult.fromJson(
      await _api.upload('/api/smart-add/image', Upload('image', image, 'photo.jpg')) as Map<String, dynamic>);

  // ---- saving goals ----

  Future<GoalsOverview> goals() async =>
      GoalsOverview.fromJson(await _api.get('/api/goals') as Map<String, dynamic>);

  Future<Goal> createGoal(GoalInput input) async =>
      Goal.fromJson(await _api.post('/api/goals', input.toJson()) as Map<String, dynamic>);

  Future<Goal> updateGoal(String id, GoalInput input) async =>
      Goal.fromJson(await _api.put('/api/goals/${Uri.encodeComponent(id)}', input.toJson()) as Map<String, dynamic>);

  /// The form's live check: the goal as it would be, judged with the others ([id]: the one being
  /// changed). Nothing is saved.
  Future<Goal> previewGoal(GoalInput input, {String? id}) async => Goal.fromJson(
      await _api.post('/api/goals/preview', {...input.toJson(), 'id': ?id}) as Map<String, dynamic>);

  /// "Put aside": adds to what's saved so far.
  Future<Goal> addToGoal(String id, int amountPaise) async => Goal.fromJson(
      await _api.post('/api/goals/${Uri.encodeComponent(id)}/add', {'amountPaise': amountPaise}) as Map<String, dynamic>);

  /// Takes money out of a goal again; at most what it has saved.
  Future<Goal> withdrawFromGoal(String id, int amountPaise) async => Goal.fromJson(await _api
      .post('/api/goals/${Uri.encodeComponent(id)}/withdraw', {'amountPaise': amountPaise}) as Map<String, dynamic>);

  /// "drop" (out of the plan, kept), "bought" (Completed with today's date) or "restore".
  Future<Goal> setGoalState(String id, String action) async => Goal.fromJson(
      await _api.post('/api/goals/${Uri.encodeComponent(id)}/$action', const <String, dynamic>{})
          as Map<String, dynamic>);

  /// Pay day: an amount across goals in plan order, each up to what it needs this cycle. Returns
  /// what each goal got.
  Future<List<({String id, String name, int amountPaise})>> putAsideAcrossGoals(int amountPaise) async {
    final json = await _api.post('/api/goals/put-aside-all', {'amountPaise': amountPaise}) as Map<String, dynamic>;
    return [
      for (final a in json['added'] as List<dynamic>)
        (
          id: (a as Map<String, dynamic>)['id'] as String,
          name: a['name'] as String,
          amountPaise: (a['amountPaise'] as num).toInt(),
        ),
    ];
  }

  /// What went into a goal and when, newest first (the latest 100).
  Future<List<GoalContribution>> goalHistory(String id) async => [
        for (final c in await _api.get('/api/goals/${Uri.encodeComponent(id)}/history') as List<dynamic>)
          GoalContribution.fromJson(c as Map<String, dynamic>),
      ];

  Future<void> deleteGoal(String id) async {
    await _api.delete('/api/goals/${Uri.encodeComponent(id)}');
  }

  /// A few lines on reaching the goals: (lines, usedAi).
  Future<({List<String> lines, bool usedAi})> goalCoach() async {
    final json = await _api.get('/api/goals/coach') as Map<String, dynamic>;
    return (
      lines: [for (final l in json['lines'] as List<dynamic>) l as String],
      usedAi: json['usedAi'] as bool? ?? false,
    );
  }

  /// Ask Fifty30: a question in plain words, answered from Fifty30's own totals.
  Future<AskResult> ask(String question) async =>
      AskResult.fromJson(await _api.post('/api/ask', {'question': question}) as Map<String, dynamic>);

  /// The report's own sentences (1 to 10) reworded by the AI into 2 or 3 lines; no lines when AI is off
  /// or its answer had a number that isn't in the facts.
  Future<({List<String> lines, bool usedAi})> reportInsights(List<String> facts) async {
    final json = await _api.post('/api/reports/insights', {'facts': facts}) as Map<String, dynamic>;
    return (
      lines: [for (final l in json['lines'] as List<dynamic>) l as String],
      usedAi: json['usedAi'] as bool? ?? false,
    );
  }

  /// Every expense in a date range (up to 1,000), newest first.
  Future<List<Expense>> allExpenses(String from, String to) async {
    final items = <Expense>[];
    for (var page = 0; page < 10; page++) {
      final result = await expenses(page: page, size: 100, filter: ExpenseFilter(from: from, to: to));
      items.addAll(result.items);
      if (page + 1 >= result.totalPages) break;
    }
    return items;
  }

  /// The last finished cycle in a few lines.
  Future<CycleSummary> lastCycleSummary() async =>
      CycleSummary.fromJson(await _api.get('/api/reports/last-cycle-summary') as Map<String, dynamic>);

  Future<void> deleteRecurring(String id) async {
    await _api.delete('/api/recurring-expenses/${Uri.encodeComponent(id)}');
  }

  // ---- categories ----

  Future<List<Category>> allCategories() async => [
        for (final item in await _api.get('/api/categories?includeArchived=true') as List<dynamic>)
          Category.fromJson(item as Map<String, dynamic>),
      ];

  Future<Category> createCategory(String name, BudgetType type, {String? emoji, int? limitPaise}) async =>
      Category.fromJson(await _api.post(
          '/api/categories', {'name': name, 'type': type.apiName, 'emoji': ?emoji, 'limitPaise': ?limitPaise})
          as Map<String, dynamic>);

  /// Only the fields given change. "Other" can only get an emoji and a limit. emoji "" removes the
  /// emoji, limitPaise 0 the limit.
  Future<Category> updateCategory(String id,
          {String? name, BudgetType? type, bool? archived, String? emoji, int? limitPaise}) async =>
      Category.fromJson(await _api.patch('/api/categories/${Uri.encodeComponent(id)}', {
        'name': ?name,
        'type': ?type?.apiName,
        'archived': ?archived,
        'emoji': ?emoji,
        'limitPaise': ?limitPaise,
      }) as Map<String, dynamic>);

  /// 409 when expenses or a recurring payment use it: archive it instead.
  Future<void> deleteCategory(String id) async {
    await _api.delete('/api/categories/${Uri.encodeComponent(id)}');
  }

  // ---- settings ----

  Future<Cycle> currentCycle() async =>
      Cycle.fromJson(await _api.get('/api/cycles/current') as Map<String, dynamic>);

  /// This cycle onward; later cycles copy it.
  Future<Cycle> changeSalaryFromSettings(int salaryPaise) async => Cycle.fromJson(
      await _api.put('/api/cycles/current/salary', {'salaryPaise': salaryPaise}) as Map<String, dynamic>);

  Future<Cycle> changeSplit(SplitPreset split) async =>
      Cycle.fromJson(await _api.put('/api/cycles/current/split', {'split': split.apiName}) as Map<String, dynamic>);

  /// This cycle only; 0 removes it.
  Future<Cycle> changeBonus(int bonusPaise) async =>
      Cycle.fromJson(await _api.put('/api/cycles/current/bonus', {'bonusPaise': bonusPaise}) as Map<String, dynamic>);

  /// Waits one full cycle; the current pay day cancels a waiting change.
  Future<void> changePayDay(int payDay) async {
    await _api.put('/api/settings/pay-day', {'payDay': payDay});
  }

  Future<void> changeOpeningBalance(int? paise) async {
    await _api.put('/api/settings/opening-balance', {'openingBalancePaise': paise});
  }

  Future<void> changeName(String name, bool showName) async {
    await _api.put('/api/settings/name', {'name': name, 'showName': showName});
  }

  /// Deletes every expense, category, cycle and recurring payment; setup starts again.
  Future<void> resetData(String password) async {
    await _api.post('/api/account/reset', {'password': password});
  }

  /// Returns when the account will be deleted (ISO date-time). Every session ends.
  Future<String> requestDeletion(String password) async =>
      (await _api.post('/api/account/deletion', {'password': password}) as Map<String, dynamic>)['deleteAfter'] as String;

  // ---- budgets ----

  /// The stored cycle that contains [date] (YYYY-MM-DD). 404 when there is none.
  Future<CycleReport> reportFor(String date) async =>
      CycleReport.fromJson(await _api.get('/api/cycles/report?date=$date') as Map<String, dynamic>);

  /// Up to [count] cycles ending with the one containing [date] (default today), oldest first.
  Future<List<CycleTotals>> history({String? date, int count = 6}) async => [
        for (final item in await _api.get('/api/cycles/history?count=$count${date == null ? '' : '&date=$date'}') as List<dynamic>)
          CycleTotals.fromJson(item as Map<String, dynamic>),
      ];

  // ---- reports ----

  /// Every cycle with its totals, oldest first.
  Future<List<CycleTotals>> allCycles() async => [
        for (final item in await _api.get('/api/reports/cycles') as List<dynamic>)
          CycleTotals.fromJson(item as Map<String, dynamic>),
      ];

  /// The last [count] cycles up to the current one, with spending per category.
  Future<CategoryTrendsData> categoryTrends({int count = 6}) async =>
      CategoryTrendsData.fromJson(await _api.get('/api/reports/categories?count=$count') as Map<String, dynamic>);

  /// The cycles that start in [year], with spending per category.
  Future<CategoryTrendsData> year(int year) async =>
      CategoryTrendsData.fromJson(await _api.get('/api/reports/year?year=$year') as Map<String, dynamic>);

  /// Daily totals for the last [weeks] Monday-to-Sunday weeks.
  Future<WeeklyData> weekly({int weeks = 8}) async =>
      WeeklyData.fromJson(await _api.get('/api/reports/weekly?weeks=$weeks') as Map<String, dynamic>);

  // ---- Smart add ----

  /// Reads expenses out of a quick line or a bank/UPI message. Nothing is saved.
  /// [spoken]: the text came from speech recognition.
  Future<SmartAddResult> readSmartAdd(String text, {bool spoken = false}) async => SmartAddResult.fromJson(
      await _api.post('/api/smart-add/read', {'text': text, if (spoken) 'spoken': true}) as Map<String, dynamic>);
}
