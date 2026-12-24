import 'package:fifty30/features/budgets/budgets_screen.dart';
import 'package:fifty30/features/dashboard/dashboard_screen.dart';
import 'package:fifty30/features/expenses/expenses_screen.dart';
import 'package:fifty30/features/recurring/subscriptions_screen.dart';
import 'package:fifty30/features/reports/reports_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

// Android's largest font size (200%) on a phone: every main screen still lays out, top to bottom,
// with nothing cut off. An overflow anywhere fails the test and names the widget.
void main() {
  final screens = <String, Widget>{
    'Home': const DashboardScreen(),
    'Expenses': const ExpensesScreen(),
    'Budgets': const BudgetsScreen(),
    'Reports': const ReportsScreen(),
    'Subscriptions': const SubscriptionsScreen(),
  };

  for (final MapEntry(key: name, value: screen) in screens.entries) {
    testWidgets('$name works at the largest font size', (tester) async {
      // Every overflow in full, with the file and line of the widget, not just the first one.
      final problems = <String>[];
      final report = FlutterError.onError;
      FlutterError.onError = (details) => problems.add(details.toString());
      addTearDown(() => FlutterError.onError = report);
      await pumpScreen(tester, FakeServer(), screen, textScale: 2);
      // Lists build lazily: scroll to the end so every card is laid out once.
      final list = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;
      for (var i = 0; i < 12; i++) {
        await tester.drag(list, const Offset(0, -600), warnIfMissed: false);
        await tester.pumpAndSettle();
      }
      await closeScreen(tester);
      FlutterError.onError = report;
      expect(problems, isEmpty, reason: problems.join('\n\n'));
    });
  }
}
