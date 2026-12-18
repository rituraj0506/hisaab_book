// Back in the app after a while: the open tab loads fresh numbers by itself
// (owner, 18 Dec 2026). A quick look at another app loads nothing.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/features/dashboard/presentation/pages/home_page.dart';

import 'dashboard_test.dart' show HomeServer, dashboardCalls, pumpHome;

void main() {
  late DateTime now;

  setUp(() {
    now = DateTime(2026, 12, 18, 10);
    HomePage.clock = () => now;
  });
  tearDown(() => HomePage.clock = DateTime.now);

  /// Sends the app to the background, moves the clock, brings it back, step
  /// by step as a phone does.
  Future<void> away(WidgetTester tester, Duration d) async {
    for (final st in [
      AppLifecycleState.inactive,
      AppLifecycleState.hidden,
      AppLifecycleState.paused,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(st);
    }
    await tester.pump();
    now = now.add(d);
    for (final st in [
      AppLifecycleState.hidden,
      AppLifecycleState.inactive,
      AppLifecycleState.resumed,
    ]) {
      tester.binding.handleAppLifecycleStateChanged(st);
    }
    await tester.pumpAndSettle();
  }

  testWidgets('away 6 minutes: Home loads its numbers again', (tester) async {
    final adapter = await pumpHome(tester, HomeServer());
    final before = dashboardCalls(adapter);
    await away(tester, const Duration(minutes: 6));
    expect(dashboardCalls(adapter), before + 1);
    expect(find.text('Loan book · still to collect'), findsOneWidget);
  });

  testWidgets('away 1 minute (a call): nothing is loaded', (tester) async {
    final adapter = await pumpHome(tester, HomeServer());
    final before = adapter.requests.length;
    await away(tester, const Duration(minutes: 1));
    expect(adapter.requests.length, before);
  });

  testWidgets('a new day, even 2 minutes later: fresh numbers', (tester) async {
    now = DateTime(2026, 12, 18, 23, 59);
    final adapter = await pumpHome(tester, HomeServer());
    final before = dashboardCalls(adapter);
    await away(tester, const Duration(minutes: 2)); // 00:01 on 19 Dec
    expect(dashboardCalls(adapter), before + 1);
  });

  testWidgets('on the Loans tab: the loans list loads again, not Home', (
    tester,
  ) async {
    final adapter = await pumpHome(tester, HomeServer());
    await tester.tap(find.text('Loans').last);
    await tester.pumpAndSettle();
    final home = dashboardCalls(adapter);
    final loans = adapter.paths.where((p) => p == '/loans').length;
    await away(tester, const Duration(minutes: 10));
    expect(adapter.paths.where((p) => p == '/loans').length, loans + 1);
    expect(dashboardCalls(adapter), home);
  });
}
