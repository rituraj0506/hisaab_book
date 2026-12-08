// Module 11 (Home): Home numbers are fresh after things done from Home.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'borrower_manage_test.dart' show field;
import 'borrowers_test.dart' show borrowerJson;
import 'dashboard_test.dart' show HomeServer, dashboardCalls, pumpHome;

/// Home server that can also save a borrower.
class AddServer extends HomeServer {
  @override
  (int, Map<String, dynamic>) call(RequestOptions o) {
    if (o.path == '/borrowers' && o.method == 'POST') {
      return (
        201,
        {
          'success': true,
          'data': {'borrower': borrowerJson()},
        },
      );
    }
    return super.call(o);
  }
}

void main() {
  // BUG-17 (fixed): Home shows "Borrowers N" in This month, but adding a borrower from
  // the Home tile did not ask Home again, so N stayed old.
  testWidgets('add a borrower from Home: Home numbers are asked again (BUG-17)', (tester) async {
    final adapter = await pumpHome(tester, AddServer());
    final before = dashboardCalls(adapter);
    await tester.tap(find.text('Add Borrower'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Full name'), 'Mohan Lal');
    await tester.enterText(field('Mobile number'), '9988776655');
    await tester.pump();
    await tester.ensureVisible(find.text('Save Borrower'));
    await tester.tap(find.text('Save Borrower'));
    await tester.pumpAndSettle();
    expect(dashboardCalls(adapter), greaterThan(before));
  });

  testWidgets('Add Borrower left without saving: Home is not asked again', (tester) async {
    final adapter = await pumpHome(tester, AddServer());
    final before = dashboardCalls(adapter);
    await tester.tap(find.text('Add Borrower'));
    await tester.pumpAndSettle();
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(dashboardCalls(adapter), before);
  });

  testWidgets('the person+ icon in the header refreshes Home too', (tester) async {
    final adapter = await pumpHome(tester, AddServer());
    final before = dashboardCalls(adapter);
    await tester.tap(find.byTooltip('Add borrower'));
    await tester.pumpAndSettle();
    await tester.enterText(field('Full name'), 'Mohan Lal');
    await tester.enterText(field('Mobile number'), '9988776655');
    await tester.pump();
    await tester.ensureVisible(find.text('Save Borrower'));
    await tester.tap(find.text('Save Borrower'));
    await tester.pumpAndSettle();
    expect(dashboardCalls(adapter), greaterThan(before));
  });
}
