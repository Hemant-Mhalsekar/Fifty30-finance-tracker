import 'package:fifty30/data/api_exception.dart';
import 'package:fifty30/data/key_value_store.dart';
import 'package:fifty30/data/models.dart';
import 'package:fifty30/data/offline_queue.dart';
import 'package:flutter_test/flutter_test.dart';

PendingExpense pending(String id, {String? error}) => PendingExpense(
      clientId: id,
      expense: NewExpense(amountPaise: 100, categoryId: 'c1', description: 'Tea $id', expenseDate: '2026-12-14'),
      categoryName: 'Dining',
      savedAt: '2026-12-14',
      error: error,
    );

void main() {
  test('kept per user and survives a restart', () async {
    final store = MemoryStore();
    await OfflineQueue(store, 'u1').save([pending('a'), pending('b')]);
    expect((await OfflineQueue(store, 'u1').load()).map((p) => p.clientId), ['a', 'b']);
    expect(await OfflineQueue(store, 'u2').load(), isEmpty);
    await OfflineQueue(store, 'u1').save([]);
    expect(store.values, isEmpty);
  });

  test('sends oldest first and stops at the first that must wait', () async {
    final sent = <String>[];
    final left = await sendPending([pending('a'), pending('b'), pending('c')], (item) async {
      if (item.clientId == 'b') throw const ApiException(0, noConnectionMessage);
      sent.add(item.clientId);
    });
    expect(sent, ['a']);
    expect(left.map((p) => p.clientId), ['b', 'c']);
  });

  test('a refused one keeps the message and the rest still go', () async {
    final left = await sendPending([pending('a'), pending('b'), pending('old', error: 'This category is archived')],
        (item) async {
      if (item.clientId == 'a') throw const ApiException(409, 'This category is archived');
    });
    expect(left.map((p) => (p.clientId, p.error)), [('a', 'This category is archived'), ('old', 'This category is archived')]);
  });
}
