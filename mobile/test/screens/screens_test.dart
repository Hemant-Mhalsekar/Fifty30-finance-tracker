import 'package:fifty30/features/budgets/budgets_screen.dart';
import 'package:fifty30/features/dashboard/dashboard_screen.dart';
import 'package:fifty30/features/expenses/expenses_screen.dart';
import 'package:fifty30/features/reports/reports_screen.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'fake_server.dart';

// Each main screen opens with sample data on a phone-sized display: nothing throws, nothing
// overflows, and the figures that matter are on screen.
void main() {
  testWidgets('Home greets by name and leads with what can be spent today', (tester) async {
    final server = FakeServer();
    await pumpScreen(tester, server, const DashboardScreen());

    expect(find.textContaining('Asha'), findsWidgets);
    expect(find.text('Safe to spend today'), findsOneWidget);
    expect(find.text('Say it'), findsOneWidget);
    expect(find.text('Scan bill'), findsOneWidget);
    expect(find.text('Needs'), findsWidgets);
    await tester.scrollUntilVisible(find.text('Swiggy dinner'), 300);
    expect(find.text('Swiggy dinner'), findsOneWidget);
    await closeScreen(tester);
  });

  testWidgets('Expenses lists the cycle by day with totals, and the type chips filter it', (tester) async {
    final server = FakeServer();
    await pumpScreen(tester, server, const ExpensesScreen());

    expect(find.text('₹22,640 across 2 expenses'), findsOneWidget);
    expect(find.text('House rent'), findsOneWidget);
    expect(find.text('Swiggy dinner'), findsOneWidget);
    // It opens on this pay cycle, like the website.
    final first = server.requests.lastWhere((u) => u.path == '/api/expenses');
    expect(first.queryParameters['from'], server.start);
    expect(first.queryParameters['to'], server.end);

    final wants = find.widgetWithText(ChoiceChip, 'Wants');
    await tester.ensureVisible(wants);
    await tester.tap(wants);
    await tester.pumpAndSettle();
    expect(server.requests.lastWhere((u) => u.path == '/api/expenses').queryParameters['type'], 'WANT');
    expect(find.text('₹640 across 1 expense'), findsOneWidget);
    expect(find.text('House rent'), findsNothing);
    await closeScreen(tester);
  });

  testWidgets('Reports opens on this cycle and switches to trends', (tester) async {
    final server = FakeServer();
    await pumpScreen(tester, server, const ReportsScreen());

    expect(find.textContaining('cycle so far'), findsOneWidget);
    expect(find.text('Income'), findsOneWidget);
    expect(find.text('₹85,000'), findsOneWidget);
    // There is no cycle before this one: the comparison is left out, not an error.
    expect(find.textContaining('Something went wrong'), findsNothing);
    await tester.scrollUntilVisible(find.text('Where it went'), 300);
    expect(find.text('Rent'), findsOneWidget);

    await tester.scrollUntilVisible(find.text('Trends'), -300);
    await tester.tap(find.text('Trends'));
    await tester.pumpAndSettle();
    expect(find.text('Spending month by month'), findsOneWidget);
    expect(find.textContaining('Something went wrong'), findsNothing);
    await closeScreen(tester);
  });

  testWidgets('Budgets shows each bucket by category and stops at the first cycle', (tester) async {
    final server = FakeServer();
    await pumpScreen(tester, server, const BudgetsScreen());

    expect(find.text('Current cycle'), findsOneWidget);
    expect(find.text('Needs · 50%'), findsOneWidget);
    expect(find.textContaining('Rent'), findsWidgets);

    await tester.tap(find.byTooltip('Previous cycle'));
    await tester.pumpAndSettle();
    expect(find.text('There is no earlier cycle.'), findsOneWidget);
    expect(find.text('Current cycle'), findsOneWidget);
    await closeScreen(tester);
  });
}
