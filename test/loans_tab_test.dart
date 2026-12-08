// Module 4 (loans list) in the app: the Loans tab shows fresh numbers when opened.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dashboard_test.dart' show HomeServer, pumpHome;
import 'helpers/fake_adapter.dart';

int loanListCalls(FakeAdapter a) =>
    a.requests.where((r) => r.path == '/loans' && r.method == 'GET').length;

/// Home server whose Loans list has one loan; the list can be made to fail.
class LoansServer extends HomeServer {
  bool failList = false;

  @override
  (int, Map<String, dynamic>) call(RequestOptions o) {
    if (o.path == '/loans' && o.method == 'GET') {
      if (failList) return (500, {'success': false, 'message': 'Server is down'});
    }
    return super.call(o);
  }
}

void main() {
  // BUG-11 (fixed): the Loans tab loaded once when the app opened and again only after a
  // loan was opened from it, so payments taken from Home / Collections left it old.
  testWidgets('coming back to the Loans tab loads fresh numbers (BUG-11)', (tester) async {
    final adapter = await pumpHome(tester, HomeServer());
    await tester.tap(find.text('Loans').last);
    await tester.pumpAndSettle();
    final before = loanListCalls(adapter);
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Loans').last);
    await tester.pumpAndSettle();
    expect(loanListCalls(adapter), greaterThan(before));
    // The counts are asked again too.
    expect(
      adapter.requests.where((r) => r.path == '/loans/counts').length,
      greaterThan(1),
    );
  });

  testWidgets('quiet refresh that fails keeps the Loans tab as it was (no error screen)', (
    tester,
  ) async {
    final server = LoansServer();
    await pumpHome(tester, server);
    await tester.tap(find.text('Loans').last);
    await tester.pumpAndSettle();
    final shown = find.text('Server is down');
    expect(shown, findsNothing);
    await tester.tap(find.text('Home').last);
    await tester.pumpAndSettle();
    server.failList = true;
    await tester.tap(find.text('Loans').last);
    await tester.pumpAndSettle();
    expect(shown, findsNothing);
  });
}
