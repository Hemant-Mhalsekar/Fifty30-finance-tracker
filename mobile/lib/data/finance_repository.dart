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

  Future<ExpensePage> expenses({int page = 0, int size = 20}) async =>
      ExpensePage.fromJson(await _api.get('/api/expenses?page=$page&size=$size') as Map<String, dynamic>);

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
}
