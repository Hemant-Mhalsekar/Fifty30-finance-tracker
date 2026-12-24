import 'dart:convert';

import 'package:fifty30/core/dates.dart';
import 'package:fifty30/core/theme.dart';
import 'package:fifty30/data/api_client.dart';
import 'package:fifty30/data/key_value_store.dart';
import 'package:fifty30/data/models.dart';
import 'package:fifty30/data/token_store.dart';
import 'package:fifty30/state/data.dart';
import 'package:fifty30/state/providers.dart';
import 'package:fifty30/state/session.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:material_ui/material_ui.dart';

/// A stand-in for the API with one month of sample data around today, so screens can be shown
/// without a server. Every request it answered is in [requests].
class FakeServer {
  FakeServer() {
    final today = parseIsoDate(todayIst());
    start = isoDate(DateTime.utc(today.year, today.month, 1));
    end = isoDate(DateTime.utc(today.year, today.month + 1, 0));
    this.today = todayIst();
  }

  late final String start;
  late final String end;
  late final String today;
  final requests = <Uri>[];

  Map<String, dynamic> get cycle => {
        'periodStart': start,
        'periodEnd': end,
        'salaryPaise': 8500000,
        'bonusPaise': 0,
        'needsPaise': 4250000,
        'wantsPaise': 2550000,
        'savingsPaise': 1700000,
        'needsPct': 50,
        'wantsPct': 30,
        'savingsPct': 20,
        'salaryConfirmed': true,
      };

  static const categories = [
    {'id': 'c-rent', 'name': 'Rent', 'type': 'NEED', 'archived': false},
    {'id': 'c-dining', 'name': 'Dining', 'type': 'WANT', 'archived': false},
    {'id': 'c-sip', 'name': 'Investments', 'type': 'INVESTMENT', 'archived': false},
  ];

  List<Map<String, dynamic>> get expenses => [
        {'id': 'e2', 'categoryId': 'c-dining', 'type': 'WANT', 'amountPaise': 64000, 'expenseDate': today, 'description': 'Swiggy dinner'},
        {'id': 'e1', 'categoryId': 'c-rent', 'type': 'NEED', 'amountPaise': 2200000, 'expenseDate': start, 'description': 'House rent'},
      ];

  Map<String, dynamic> get report {
    final elapsed = parseIsoDate(today).difference(parseIsoDate(start)).inDays + 1;
    final total = parseIsoDate(end).difference(parseIsoDate(start)).inDays + 1;
    return {
      'cycle': cycle,
      'days': {'total': total, 'elapsed': elapsed, 'remaining': total - elapsed},
      'needs': {'allocatedPaise': 4250000, 'spentPaise': 2200000, 'remainingPaise': 2050000, 'overspent': false},
      'wants': {'allocatedPaise': 2550000, 'spentPaise': 64000, 'remainingPaise': 2486000, 'overspent': false},
      'savings': {'plannedPaise': 1700000, 'savedPaise': 6036000, 'investedPaise': 0, 'deficit': false},
      'totalLoggedPaise': 2264000,
      'spendingExceedsSalary': false,
      'expenseCount': 2,
      'categories': [
        {'categoryId': 'c-rent', 'name': 'Rent', 'archived': false, 'type': 'NEED', 'spentPaise': 2200000, 'expenseCount': 1},
        {'categoryId': 'c-dining', 'name': 'Dining', 'archived': false, 'type': 'WANT', 'spentPaise': 64000, 'expenseCount': 1},
      ],
      'daily': [
        {'date': start, 'type': 'NEED', 'spentPaise': 2200000},
        {'date': today, 'type': 'WANT', 'spentPaise': 64000},
      ],
    };
  }

  Object? answer(Uri url) {
    final q = url.queryParameters;
    switch (url.path) {
      case '/api/cycles/current/report':
        return report;
      case '/api/cycles/current':
        return cycle;
      case '/api/categories':
        return categories;
      case '/api/recurring-expenses':
        return const [];
      case '/api/expenses':
        final type = q['type'];
        final items = [for (final e in expenses) if (type == null || e['type'] == type) e];
        final sum = items.fold<int>(0, (t, e) => t + (e['amountPaise'] as int));
        return {
          'items': items,
          'page': 0,
          'size': 20,
          'totalItems': items.length,
          'totalPages': 1,
          'totalPaise': sum,
          'dayTotals': [
            for (final e in items) {'date': e['expenseDate'], 'totalPaise': e['amountPaise']},
          ],
        };
      case '/api/reports/categories':
        return {'cycles': [cycle], 'rows': const []};
      case '/api/cycles/history':
      case '/api/reports/cycles':
        return [
          {'cycle': cycle, 'needsSpentPaise': 2200000, 'wantsSpentPaise': 64000, 'investedPaise': 0, 'savedPaise': 6236000, 'expenseCount': 2},
        ];
      default:
        // Anything else, such as the cycle before the first one, does not exist.
        return null;
    }
  }

  ApiClient client() => ApiClient(
        baseUrl: 'https://api.test',
        tokens: MemoryTokenStore('refresh'),
        client: MockClient((request) async {
          if (request.url.path == '/api/auth/app/refresh') {
            return _json(200, {'accessToken': 'a', 'refreshToken': 'refresh', 'accountRestored': false});
          }
          requests.add(request.url);
          final body = answer(request.url);
          return body == null ? _json(404, {'error': 'Not Found', 'message': 'Not found'}) : _json(200, body);
        }),
      );

  static http.Response _json(int status, Object body) =>
      http.Response.bytes(utf8.encode(jsonEncode(body)), status, headers: {'content-type': 'application/json'});
}

/// Signed in as Asha, without starting the real session (no server wake-up, no storage).
class SignedInAsAsha extends SessionController {
  @override
  Session build() => const SignedIn(Me(
        id: 'u1',
        email: 'asha.demo@example.com',
        name: 'Asha',
        showName: true,
        payDay: 1,
        openingBalancePaise: null,
      ));
}

/// Shows [screen] on a phone-sized display (a Pixel's 411 x 914) with the app's light colours.
/// [textScale] is the phone's font size setting: 2.0 is Android's largest (200%).
Future<void> pumpScreen(WidgetTester tester, FakeServer server, Widget screen, {double textScale = 1}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.625;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(ProviderScope(
    overrides: [
      apiClientProvider.overrideWithValue(server.client()),
      keyValueStoreProvider.overrideWithValue(MemoryStore()),
      sessionProvider.overrideWith(SignedInAsAsha.new),
    ],
    // No Google Fonts here: tests never download anything.
    child: MaterialApp(
      theme: ThemeData(useMaterial3: true, extensions: const [Palette.light]),
      home: Scaffold(body: screen),
      builder: textScale == 1
          ? null
          : (context, child) => MediaQuery(
                data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(textScale)),
                child: child!,
              ),
    ),
  ));
  await tester.pumpAndSettle();
}

/// Removes the screen, so timers (the offline queue's) stop before the test ends.
Future<void> closeScreen(WidgetTester tester) => tester.pumpWidget(const SizedBox());
