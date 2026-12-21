import 'package:fifty30/notifications/push_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a tapped notification opens a screen of this app, never anything outside it', () {
    expect(appPath('/add'), '/add');
    expect(appPath('/recurring'), '/');
    expect(appPath('/reports?view=trends&by=weeks'), '/reports?view=trends&by=weeks');
    expect(appPath('/reports?view=x&next=https://evil.example'), '/reports?view=x');
    expect(appPath('/reports'), '/reports');
    expect(appPath('/settings'), '/settings');
    expect(appPath('/budgets'), '/budgets');
    expect(appPath('//evil.example/x'), '/');
    expect(appPath('https://evil.example'), '/');
    expect(appPath(null), '/');
  });
}
