import 'dart:async';
import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart' show ThemeMode;
import 'package:uuid/uuid.dart';

import '../core/dates.dart';
import '../data/api_exception.dart';
import '../data/finance_repository.dart';
import '../data/key_value_store.dart';
import '../data/models.dart';
import '../data/offline_queue.dart';
import '../notifications/push_service.dart';
import 'providers.dart';
import 'session.dart';

final keyValueStoreProvider = Provider<KeyValueStore>((ref) => PrefsStore());

final repositoryProvider = Provider<FinanceRepository>((ref) => FinanceRepository(ref.watch(apiClientProvider)));

/// The signed-in user's id, or null. Data providers depend on it, so they reset on logout.
final userIdProvider = Provider<String?>((ref) {
  final session = ref.watch(sessionProvider);
  return session is SignedIn ? session.me.id : null;
});

final reportProvider = FutureProvider<CycleReport>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).currentReport();
});

final recurringProvider = FutureProvider<List<RecurringExpense>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).recurring();
});

/// The newest 50 expenses: recent transactions, chip order and "Log again".
final recentExpensesProvider = FutureProvider<List<Expense>>((ref) async {
  ref.watch(userIdProvider);
  return (await ref.watch(repositoryProvider).expenses(size: 50)).items;
});

/// The categories, kept on the phone too, so Add expense works without a connection.
final categoriesProvider = FutureProvider<List<Category>>((ref) async {
  final userId = ref.watch(userIdProvider);
  final store = ref.watch(keyValueStoreProvider);
  final key = 'fifty30.categories.$userId';
  try {
    final categories = await ref.watch(repositoryProvider).categories();
    await store.write(key, jsonEncode([for (final c in categories) c.toJson()]));
    return categories;
  } on ApiException catch (e) {
    final saved = isRetryable(e.status) ? await store.read(key) : null;
    if (saved == null) rethrow;
    return [for (final item in jsonDecode(saved) as List<dynamic>) Category.fromJson(item as Map<String, dynamic>)];
  }
});

/// Accounts and net worth (balances moved by expenses paid from them).
final netWorthProvider = FutureProvider<NetWorth>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).netWorth();
});

final friendsProvider = FutureProvider<List<Friend>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).friends();
});

/// Saving goals with their plans.
final goalsProvider = FutureProvider<GoalsOverview>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).goals();
});

/// Payments that look monthly, offered on Recurring.
final recurringSuggestionsProvider = FutureProvider<List<RecurringSuggestion>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).recurringSuggestions();
});

/// The last finished cycle in a few lines (Home in a cycle's first week, Reports).
final cycleSummaryProvider = FutureProvider<CycleSummary>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).lastCycleSummary();
});

/// The last 8 weeks day by day: the no-spend streak on Home.
final weeklyProvider = FutureProvider<WeeklyData>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).weekly(weeks: 8);
});

/// Reloads everything on the dashboard after a change made on a screen.
void refreshAll(WidgetRef ref) {
  ref.invalidate(reportProvider);
  ref.invalidate(weeklyProvider);
  ref.invalidate(cycleSummaryProvider);
  ref.invalidate(recurringProvider);
  ref.invalidate(recentExpensesProvider);
  ref.invalidate(friendsProvider);
  ref.invalidate(netWorthProvider);
}

final pendingProvider = NotifierProvider<PendingController, List<PendingExpense>>(PendingController.new);

/// Expenses saved on the phone and not sent yet, and the sending of them: on start, every
/// minute while some are waiting, when the app comes back to the front, and on pull to refresh.
class PendingController extends Notifier<List<PendingExpense>> {
  OfflineQueue? _queue;
  Timer? _timer;
  bool _syncing = false;

  @override
  List<PendingExpense> build() {
    final userId = ref.watch(userIdProvider);
    _queue = userId == null ? null : OfflineQueue(ref.watch(keyValueStoreProvider), userId);
    _timer = Timer.periodic(const Duration(seconds: 60), (_) {
      if (state.any((p) => p.error == null)) unawaited(sync());
    });
    ref.onDispose(() => _timer?.cancel());
    Future.microtask(() async {
      final queue = _queue;
      if (queue == null) return;
      state = await queue.load();
      await sync();
    });
    return const [];
  }

  /// Saves the expense: sent at once when possible, otherwise kept on the phone.
  /// Returns true when it was sent. Throws ApiException when the server refused it.
  Future<bool> add(NewExpense expense, Category category) async {
    final clientId = const Uuid().v4();
    try {
      await ref.read(repositoryProvider).createExpense(expense, clientId: clientId);
      _changed();
      return true;
    } on ApiException catch (e) {
      // A session that ended is handled by the login screen, not the queue.
      if (!isRetryable(e.status) || e.status == 401 || _queue == null) rethrow;
      await _save([
        ...state,
        PendingExpense(clientId: clientId, expense: expense, categoryName: category.name, savedAt: todayIst()),
      ]);
      return false;
    }
  }

  Future<void> sync() async {
    final queue = _queue;
    if (queue == null || _syncing || !state.any((p) => p.error == null)) return;
    _syncing = true;
    try {
      final repository = ref.read(repositoryProvider);
      final before = state.length;
      final left = await sendPending(state, (item) => repository.createExpense(item.expense, clientId: item.clientId));
      await _save(left);
      if (left.length < before) _changed();
    } finally {
      _syncing = false;
    }
  }

  /// After a reset or deletion: the categories they point at are gone.
  Future<void> clearAll() => _save(const []);

  Future<void> discard(String clientId) => _save([for (final p in state) if (p.clientId != clientId) p]);

  /// Clears the refused message so it is sent again.
  Future<void> retry(String clientId) async {
    await _save([for (final p in state) p.clientId == clientId ? p.withError(null) : p]);
    await sync();
  }

  Future<void> _save(List<PendingExpense> items) async {
    state = items;
    await _queue?.save(items);
  }

  void _changed() {
    ref.invalidate(reportProvider);
    ref.invalidate(recurringProvider);
    ref.invalidate(recentExpensesProvider);
  }
}

final pushServiceProvider = Provider<PushService>(
  (ref) => PushService(ref.watch(apiClientProvider), ref.watch(keyValueStoreProvider)),
);

/// Every category, archived ones too: the Categories screen.
final allCategoriesProvider = FutureProvider<List<Category>>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).allCategories();
});

/// After a category change: every list that shows categories, and the numbers that use them.
void refreshCategories(WidgetRef ref) {
  ref.invalidate(allCategoriesProvider);
  ref.invalidate(categoriesProvider);
  refreshAll(ref);
}

/// The current cycle, for Settings (salary, split, bonus).
final currentCycleProvider = FutureProvider<Cycle>((ref) {
  ref.watch(userIdProvider);
  return ref.watch(repositoryProvider).currentCycle();
});

final themeModeProvider = NotifierProvider<ThemeModeController, ThemeMode>(ThemeModeController.new);

/// System, light or dark, saved on this phone (like the website, per device).
class ThemeModeController extends Notifier<ThemeMode> {
  static const _key = 'fifty30.theme';

  @override
  ThemeMode build() {
    Future.microtask(() async {
      final saved = await ref.read(keyValueStoreProvider).read(_key);
      final mode = ThemeMode.values.where((m) => m.name == saved).firstOrNull;
      if (mode != null) state = mode;
    });
    return ThemeMode.system;
  }

  Future<void> set(ThemeMode mode) async {
    state = mode;
    await ref.read(keyValueStoreProvider).write(_key, mode.name);
  }
}
