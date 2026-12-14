import 'dart:convert';

import 'api_exception.dart';
import 'key_value_store.dart';
import 'models.dart';

/// An expense saved on the phone because it could not be sent. clientId goes with it, so the
/// server stores it once however often it is sent.
class PendingExpense {
  const PendingExpense({
    required this.clientId,
    required this.expense,
    required this.categoryName,
    required this.savedAt,
    this.error,
  });

  factory PendingExpense.fromJson(Map<String, dynamic> json) => PendingExpense(
        clientId: json['clientId'] as String,
        expense: NewExpense.fromJson(json['expense'] as Map<String, dynamic>),
        categoryName: json['categoryName'] as String,
        savedAt: json['savedAt'] as String,
        error: json['error'] as String?,
      );

  final String clientId;
  final NewExpense expense;
  final String categoryName;
  final String savedAt;

  /// Set when the server refused it (an archived category, say). It then waits for the user.
  final String? error;

  PendingExpense withError(String? message) => PendingExpense(
        clientId: clientId,
        expense: expense,
        categoryName: categoryName,
        savedAt: savedAt,
        error: message,
      );

  Map<String, dynamic> toJson() => {
        'clientId': clientId,
        'expense': expense.toJson(),
        'categoryName': categoryName,
        'savedAt': savedAt,
        if (error != null) 'error': error,
      };
}

/// Worth trying again later: no connection, a sleeping or failing server, a rate limit, or an
/// ended session (the user logs in again and it goes then).
bool isRetryable(int status) => status == 0 || status == 401 || status == 408 || status == 429 || status >= 500;

/// The waiting expenses of one user, in the order they were saved. Per user, so another account
/// on the same phone never sends someone else's.
class OfflineQueue {
  OfflineQueue(this._store, String userId) : _key = 'fifty30.pending.$userId';

  final KeyValueStore _store;
  final String _key;

  Future<List<PendingExpense>> load() async {
    final raw = await _store.read(_key);
    if (raw == null) return [];
    try {
      return [for (final item in jsonDecode(raw) as List<dynamic>) PendingExpense.fromJson(item as Map<String, dynamic>)];
    } on Object {
      // Unreadable (an older format): better an empty list than a crash on every start.
      return [];
    }
  }

  Future<void> save(List<PendingExpense> items) async {
    if (items.isEmpty) {
      await _store.remove(_key);
    } else {
      await _store.write(_key, jsonEncode([for (final p in items) p.toJson()]));
    }
  }
}

/// Sends the waiting expenses oldest first. Stops at the first one that should be retried later
/// (the rest would fail the same way); a refused one keeps its message and waits for the user.
/// Returns what is still waiting.
Future<List<PendingExpense>> sendPending(
  List<PendingExpense> items,
  Future<void> Function(PendingExpense item) send,
) async {
  final left = <PendingExpense>[];
  var stopped = false;
  for (final item in items) {
    if (stopped || item.error != null) {
      left.add(item);
      continue;
    }
    try {
      await send(item);
    } on ApiException catch (e) {
      if (isRetryable(e.status)) {
        stopped = true;
        left.add(item);
      } else {
        left.add(item.withError(e.message));
      }
    }
  }
  return left;
}
