// Module 2 (borrowers) in the app, on top of borrowers_test / borrower_manage_test:
// search, list errors, saving errors, double tap, leaving a half-filled form,
// a borrower removed on another phone, and fresh numbers on the Borrowers tab.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/features/borrowers/presentation/widgets/borrower_validators.dart';

import 'borrower_manage_test.dart' show pumpApp, field;
import 'helpers/fake_adapter.dart';
import 'helpers/fake_borrower_server.dart';

/// The fake borrower server, plus switches to make calls fail.
class FlakyServer extends FakeBorrowerServer {
  /// Fail the next borrower list call(s) with this status.
  int? failListWith;
  int failListTimes = 1;

  /// Fail the next add (POST /borrowers) with this status.
  int? failAddWith;

  @override
  (int, Map<String, dynamic>) handle(RequestOptions o) {
    final isList = o.path == '/borrowers' && o.method == 'GET';
    if (isList && failListWith != null) {
      final s = failListWith!;
      if (--failListTimes <= 0) failListWith = null;
      return (s, {'success': false, 'message': 'Server is down'});
    }
    if (o.path == '/borrowers' && o.method == 'POST' && failAddWith != null) {
      final s = failAddWith!;
      failAddWith = null;
      return (s, {'success': false, 'message': 'Could not save. Try again.'});
    }
    return super.handle(o);
  }
}

/// Fails GET /borrowers/:id while [failProfile] is on.
class ProfileFailServer extends FakeBorrowerServer {
  bool failProfile = false;

  @override
  (int, Map<String, dynamic>) handle(RequestOptions o) {
    final one = RegExp(r'^/borrowers/[^/]+$').hasMatch(o.path);
    if (failProfile && one && o.method == 'GET') {
      return (500, {'success': false, 'message': 'Server is down'});
    }
    return super.handle(o);
  }
}

int posts(FakeAdapter a) => a.requests
    .where((r) => r.path == '/borrowers' && r.method == 'POST')
    .length;

int listCalls(FakeAdapter a) => a.requests
    .where((r) => r.path == '/borrowers' && r.method == 'GET')
    .length;

Finder searchBox() => find.widgetWithText(TextField, 'Search by name, mobile or village');

void main() {
  group('list and search', () {
    FlakyServer seeded() => FlakyServer()
      ..seed(name: 'Rakesh Kumar', mobile: '9876543210', address: {'city': 'Rampur'})
      ..seed(name: 'Sita Devi', mobile: '9123456780', address: {'city': 'Sitapur'})
      ..seed(name: 'रमेश यादव', mobile: '9000000001');

    testWidgets('name (any case), part of mobile, village, Hindi', (tester) async {
      await pumpApp(tester, seeded());
      for (final (q, expectName) in [
        ('RAKESH', 'Rakesh Kumar'),
        ('345678', 'Sita Devi'),
        ('rampur', 'Rakesh Kumar'),
        ('रमेश', 'रमेश यादव'),
      ]) {
        await tester.enterText(searchBox(), q);
        await tester.pump();
        expect(find.text(expectName), findsOneWidget, reason: q);
      }
      // "sita" matches the name Sita and the village Sitapur: still one person.
      await tester.enterText(searchBox(), 'sita');
      await tester.pump();
      expect(find.text('Sita Devi'), findsOneWidget);
      expect(find.text('Rakesh Kumar'), findsNothing);
    });

    testWidgets('no match: says so; Clear search shows everyone again', (tester) async {
      await pumpApp(tester, seeded());
      await tester.enterText(searchBox(), 'zzzz');
      await tester.pumpAndSettle();
      expect(find.text('Rakesh Kumar'), findsNothing);
      await tester.tap(find.text('Clear search'));
      await tester.pumpAndSettle();
      expect(find.text('Rakesh Kumar'), findsOneWidget);
      expect(find.text('Sita Devi'), findsOneWidget);
    });

    testWidgets('server down: message and Try again loads the list', (tester) async {
      // Fails when the app opens and again when the tab is opened.
      final server = seeded()
        ..failListWith = 500
        ..failListTimes = 2;
      await pumpApp(tester, server);
      expect(find.text('Server is down'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Rakesh Kumar'), findsOneWidget);
    });

    // BUG-6 (fixed): the Borrowers tab loaded once when the app opened and kept
    // showing old "active loans / still due" after loans / payments made elsewhere.
    testWidgets('coming back to the Borrowers tab shows fresh numbers (BUG-6)', (
      tester,
    ) async {
      final server = seeded();
      final adapter = await pumpApp(tester, server);
      final before = listCalls(adapter);
      // Go to Home, something changes on the server, come back.
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      server.activeLoans[server.borrowers.keys.first] = 1;
      await tester.tap(find.text('Borrowers').last);
      await tester.pumpAndSettle();
      expect(listCalls(adapter), greaterThan(before));
      expect(find.text('₹50,000'), findsOneWidget); // the new "still due"
    });

    testWidgets('quiet refresh: if it fails, the list stays (no error screen)', (
      tester,
    ) async {
      final server = seeded();
      await pumpApp(tester, server);
      await tester.tap(find.text('Home').last);
      await tester.pumpAndSettle();
      server.failListWith = 500;
      await tester.tap(find.text('Borrowers').last);
      await tester.pumpAndSettle();
      expect(find.text('Rakesh Kumar'), findsOneWidget);
      expect(find.text('Server is down'), findsNothing);
    });
  });

  group('add form', () {
    Finder saveButton() => find.text('Save Borrower');

    // The list's "Add" button (shown once there is at least one borrower).
    Future<void> openAdd(WidgetTester tester) async {
      await tester.tap(find.text('Add'));
      await tester.pumpAndSettle();
    }

    Future<void> typeBasics(WidgetTester tester) async {
      await tester.enterText(field('Full name'), 'Mohan Lal');
      await tester.enterText(field('Mobile number'), '9988776655');
      await tester.pump();
    }

    testWidgets('server error on save: message, typed details kept, retry saves once', (
      tester,
    ) async {
      final server = FlakyServer()
        ..seed(name: 'Old One', mobile: '9000000009')
        ..failAddWith = 500;
      final adapter = await pumpApp(tester, server);
      await openAdd(tester);
      await typeBasics(tester);
      await tester.ensureVisible(saveButton());
      await tester.tap(saveButton());
      await tester.pumpAndSettle();
      expect(find.text('Could not save. Try again.'), findsOneWidget);
      expect(find.text('Mohan Lal'), findsWidgets); // still typed
      expect(server.borrowers, hasLength(1)); // only Old One
      await tester.ensureVisible(saveButton());
      await tester.tap(saveButton());
      await tester.pumpAndSettle();
      expect(posts(adapter), 2);
      expect(server.borrowers.values.last['name'], 'Mohan Lal');
    });

    testWidgets('tapping Save twice quickly adds the borrower once', (tester) async {
      final server = FlakyServer()..seed(name: 'Old One', mobile: '9000000009');
      final adapter = await pumpApp(tester, server);
      await openAdd(tester);
      await typeBasics(tester);
      await tester.ensureVisible(saveButton());
      await tester.tap(saveButton());
      await tester.tap(saveButton(), warnIfMissed: false);
      await tester.pumpAndSettle();
      expect(posts(adapter), 1);
      expect(server.borrowers, hasLength(2));
    });

    testWidgets('leaving a half-filled form asks first; Keep editing stays', (
      tester,
    ) async {
      await pumpApp(tester, FlakyServer()..seed(name: 'Old One', mobile: '9000000009'));
      await openAdd(tester);
      await tester.enterText(field('Full name'), 'Mohan');
      await tester.pump();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard borrower?'), findsOneWidget);
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Mohan'), findsWidgets);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(searchBox(), findsOneWidget); // back on the list
      expect(find.text('Mohan'), findsNothing);
    });

    testWidgets('an empty form closes without asking', (tester) async {
      await pumpApp(tester, FlakyServer()..seed(name: 'Old One', mobile: '9000000009'));
      await openAdd(tester);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Discard borrower?'), findsNothing);
      expect(field('Full name'), findsNothing);
    });
  });

  // BUG-7 (fixed): if the profile's first load failed, nothing was shown — the old
  // list copy stayed on screen as if all was fine.
  testWidgets('borrower removed on another phone: back to the list, told why (BUG-7)', (
    tester,
  ) async {
    final server = FlakyServer()
      ..seed(name: 'Rakesh Kumar')
      ..seed(name: 'Sita Devi', mobile: '9123456780');
    await pumpApp(tester, server);
    server.borrowers.remove('b1'); // Rakesh deleted elsewhere
    await tester.tap(find.text('Rakesh Kumar'));
    await tester.pumpAndSettle();
    expect(
      find.text('Rakesh Kumar is no longer in your list (removed on another phone).'),
      findsOneWidget,
    );
    expect(find.text('Sita Devi'), findsOneWidget); // back on the list
    expect(find.text('Rakesh Kumar'), findsNothing);
  });

  testWidgets('profile cannot load (server down): says so, Try again loads it', (
    tester,
  ) async {
    final server = ProfileFailServer()..seed(name: 'Rakesh Kumar');
    await pumpApp(tester, server);
    server.failProfile = true;
    await tester.tap(find.text('Rakesh Kumar'));
    await tester.pumpAndSettle();
    expect(find.text('Server is down'), findsOneWidget);
    server.failProfile = false;
    await tester.tap(find.text('Try again'));
    await tester.pumpAndSettle();
    expect(find.text('Server is down'), findsNothing);
  });

  test('app blocks letters in Aadhaar before sending (server has its own check)', () {
    for (final bad in ['23456789012A', '2345678A9012', 'ABCDEFGHIJKL']) {
      expect(BorrowerValidators.aadhaar(bad), isNotNull, reason: bad);
    }
  });
}
