// Module 13 (whole app): no internet (and server down) on every main screen — no crash,
// a clear message, and things work again once the connection is back.
import 'package:dio/dio.dart';
import 'package:flutter_test/flutter_test.dart';

import 'dashboard_test.dart' show HomeServer, pumpHome;

const offlineText = 'Cannot reach the server. Check your internet connection.';

/// Home server that can be switched off (no connection) or down (500).
class SwitchServer extends HomeServer {
  String mode = 'ok'; // ok | offline | down

  @override
  (int, Map<String, dynamic>) call(RequestOptions o) {
    if (mode == 'offline') {
      throw DioException(requestOptions: o, type: DioExceptionType.connectionError);
    }
    if (mode == 'down') {
      return (500, {'success': false, 'message': 'Server is down'});
    }
    return super.call(o);
  }
}

void main() {
  for (final mode in ['offline', 'down']) {
    final message = mode == 'offline' ? offlineText : 'Server is down';

    testWidgets('$mode from the start: every tab says so, nothing crashes', (tester) async {
      final server = SwitchServer()..mode = mode;
      await pumpHome(tester, server);
      expect(tester.takeException(), isNull);
      expect(find.text(message), findsWidgets); // Home
      for (final tab in ['Borrowers', 'Loans', 'Reports', 'Home']) {
        await tester.tap(find.text(tab).last);
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tab);
        if (tab != 'Home') {
          expect(find.textContaining(mode == 'offline' ? 'internet' : 'Server is down'), findsWidgets, reason: tab);
        }
      }
    });

    testWidgets('$mode: Collections and Graphs open and say so', (tester) async {
      final server = SwitchServer();
      await pumpHome(tester, server);
      server.mode = mode;
      for (final tile in ['Collect Payment', 'Graphs']) {
        await tester.tap(find.text(tile));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull, reason: tile);
        expect(find.textContaining(mode == 'offline' ? 'internet' : 'Server is down'), findsWidgets, reason: tile);
        await tester.pageBack();
        await tester.pumpAndSettle();
      }
    });

    // BUG-18 (fixed): Download reports — the button is pinned at the bottom,
    // but a failure message was added at the very end of the long list, out of sight. The
    // lender tapped and nothing seemed to happen.
    testWidgets('$mode: Download reports shows why it failed, in sight (BUG-18)', (tester) async {
      final server = SwitchServer();
      await pumpHome(tester, server);
      server.mode = mode;
      await tester.tap(find.text('PDF / Excel'));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('and share'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
      final shown = find.textContaining(mode == 'offline' ? 'internet' : 'Server is down');
      expect(shown, findsWidgets);
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      expect(tester.getRect(shown.first).bottom, lessThanOrEqualTo(screen.height));
    });
  }

  testWidgets('back online: Retry on Home brings the numbers', (tester) async {
    final server = SwitchServer()..mode = 'offline';
    await pumpHome(tester, server);
    expect(find.text(offlineText), findsWidgets);
    server.mode = 'ok';
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Loan book · still to collect'), findsOneWidget);
    expect(find.text(offlineText), findsNothing);
  });
}
