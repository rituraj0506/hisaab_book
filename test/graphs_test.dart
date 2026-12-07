// Graphs page: one month's money in as a pie (principal, interest, penalty,
// charges), month arrows, tap to pick a slice, empty month, errors.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/reports/data/models/monthly_models.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/presentation/pages/graphs_page.dart';

import 'helpers/fake_adapter.dart';
import 'kamai_test.dart' show FakeReportsRepository, monthlyJson;

MonthlyReport sample([DateTime? m]) =>
    MonthlyReport.fromJson(monthlyJson(m ?? DateTime(2027, 1)));

void main() {
  group('model', () {
    test('reads the server answer', () {
      final r = sample();
      expect(r.month, DateTime(2027, 1));
      expect(r.label, 'Jan 2027');
      expect(r.current, isTrue);
      expect(r.firstMonth, DateTime(2026, 11));
      expect(r.lastMonth, DateTime(2027, 1));
      expect(r.parts, {
        MonthlyPart.principal: 30000,
        MonthlyPart.interest: 12000,
        MonthlyPart.penalty: 2000,
        MonthlyPart.charges: 1000,
      });
      expect(r.total, 45000);
      expect(r.profit, 15000);
      expect((r.payments, r.loans), (18, 9));
      expect(r.isEmpty, isFalse);
    });

    test('percents are whole numbers that add up to 100', () {
      final p = sample().percents;
      expect(p, {
        MonthlyPart.principal: 67,
        MonthlyPart.interest: 27,
        MonthlyPart.penalty: 4,
        MonthlyPart.charges: 2,
      });
      final odd = MonthlyReport.fromJson({
        'month': '2027-01',
        'collected': {
          'principal': 1,
          'interest': 1,
          'penalty': 1,
          'charges': 0,
          'total': 3,
        },
      });
      expect(odd.percents.values.fold(0, (a, b) => a + b), 100);
      expect(odd.percents[MonthlyPart.charges], 0); // nothing → never rounded up
    });

    test('empty month: all zero, no division by zero', () {
      final r = sample(DateTime(2026, 12));
      expect(r.isEmpty, isTrue);
      expect(r.percents.values, everyElement(0));
    });
  });

  test('GET /reports/monthly?month=YYYY-MM', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter(
      (o) => (
        200,
        {
          'success': true,
          'data': {'monthly': monthlyJson(DateTime(2026, 11))},
        },
      ),
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ReportsRepositoryImpl(
      DioClient(storage: SecureStorage(), dio: dio),
    );
    final r = await repo.monthly(DateTime(2026, 11, 23));
    expect(adapter.requests.last.path, '/reports/monthly');
    expect(adapter.requests.last.queryParameters, {'month': '2026-11'});
    expect(r.total, 10000);
  });

  group('page', () {
    Future<FakeReportsRepository> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final repo = FakeReportsRepository();
      await tester.pumpWidget(
        RepositoryProvider<ReportsRepository>.value(
          value: repo,
          child: MaterialApp(
            theme: AppTheme.light,
            home: GraphsPage(today: DateTime(2027, 1, 20)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    Finder center() => find.byKey(const Key('pie-center-amount'));
    String centerText(WidgetTester t) => t.widget<Text>(center()).data!;

    testWidgets('this month: total in the middle, a row per part, profit', (
      tester,
    ) async {
      final repo = await pumpPage(tester);
      expect(repo.monthlyCalls.single, DateTime(2027, 1));
      expect(find.text('Jan 2027'), findsOneWidget);
      expect(centerText(tester), '₹45,000');
      expect(find.text('collected'), findsOneWidget);
      for (final (label, amount, pct) in [
        ('Principal', '₹30,000', '67%'),
        ('Interest', '₹12,000', '27%'),
        ('Penalty', '₹2,000', '4%'),
        ('Charges', '₹1,000', '2%'),
      ]) {
        final row = find.ancestor(
          of: find.text(label),
          matching: find.byType(InkWell),
        );
        expect(
          find.descendant(of: row, matching: find.text(amount)),
          findsOneWidget,
        );
        expect(find.descendant(of: row, matching: find.text(pct)), findsOneWidget);
      }
      expect(find.text('Profit (interest + penalty + charges)'), findsOneWidget);
      expect(find.text('₹15,000'), findsOneWidget);
      expect(find.text('18 payments · 9 loans'), findsOneWidget);
      // Can't go past this month.
      expect(
        tester.widget<IconButton>(find.widgetWithIcon(IconButton, Icons.chevron_right_rounded)).onPressed,
        isNull,
      );
    });

    testWidgets('tap a row or a slice: that part in the middle; tap again: total', (
      tester,
    ) async {
      await pumpPage(tester);
      await tester.tap(find.text('Interest'));
      await tester.pump();
      expect(centerText(tester), '₹12,000');
      expect(find.text('Interest · 27%'), findsOneWidget);
      await tester.tap(find.text('Interest'));
      await tester.pump();
      expect(centerText(tester), '₹45,000');

      // The ring: principal starts at 12 o'clock and goes clockwise past 3 o'clock.
      final pie = tester.getRect(find.byType(MonthlyPie));
      await tester.tapAt(Offset(pie.right - 12, pie.center.dy)); // 3 o'clock
      await tester.pump();
      expect(centerText(tester), '₹30,000');
      // Just left of 12 o'clock: the last slice (charges).
      await tester.tapAt(Offset(pie.center.dx - 8, pie.top + 12));
      await tester.pump();
      expect(centerText(tester), '₹1,000');
      // The hole picks nothing.
      await tester.tapAt(pie.center);
      await tester.pump();
      expect(centerText(tester), '₹1,000');
    });

    testWidgets('arrows: Dec empty, Nov has money, no going before Nov', (
      tester,
    ) async {
      final repo = await pumpPage(tester);
      final back = find.widgetWithIcon(IconButton, Icons.chevron_left_rounded);
      final next = find.widgetWithIcon(IconButton, Icons.chevron_right_rounded);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('Dec 2026'), findsOneWidget);
      expect(find.text('No payments in this month.'), findsOneWidget);
      expect(find.byType(MonthlyPie), findsNothing);
      await tester.tap(back);
      await tester.pumpAndSettle();
      expect(find.text('Nov 2026'), findsOneWidget);
      expect(centerText(tester), '₹10,000');
      expect(find.text('3 payments · 1 loan'), findsOneWidget);
      expect(tester.widget<IconButton>(back).onPressed, isNull);
      await tester.tap(next);
      await tester.pumpAndSettle();
      expect(find.text('Dec 2026'), findsOneWidget);
      expect(repo.monthlyCalls, [
        DateTime(2027, 1),
        DateTime(2026, 12),
        DateTime(2026, 11),
        DateTime(2026, 12),
      ]);
    });

    testWidgets('server error: says so; Try again loads it', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final repo = FakeReportsRepository()
        ..monthlyFailWith = ApiException('Server is down', statusCode: 500);
      await tester.pumpWidget(
        RepositoryProvider<ReportsRepository>.value(
          value: repo,
          child: MaterialApp(
            theme: AppTheme.light,
            home: GraphsPage(today: DateTime(2027, 1, 20)),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Server is down'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Server is down'), findsNothing);
      expect(centerText(tester), '₹45,000');
    });

    testWidgets('pie reads out its numbers for screen readers', (tester) async {
      await pumpPage(tester);
      expect(
        find.bySemanticsLabel(RegExp(r'Money in, Jan 2027: ₹45,000\. Principal ₹30,000')),
        findsOneWidget,
      );
    });
  });
}
