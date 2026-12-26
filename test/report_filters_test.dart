// Download reports filters (client requirements, 18 Dec 2026):
// R3 Expected repayments: All / Paid / Unpaid.
// R1 Overdue, Interest, Penalty: time chips + "All time" (default); Profit: time chips.
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/reports/data/models/kamai_models.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/export/report_tables.dart';
import 'package:hisabbook/features/reports/presentation/pages/report_pdf_page.dart';
import 'package:pdf/widgets.dart' as pw;

import 'helpers/fake_adapter.dart';
import 'kamai_test.dart'
    show FakeReportsRepository, monthJson, sampleStatementJson;

void main() {
  group('R3 Paid / Unpaid: model and period line', () {
    test('show comes back from the server; old servers mean All', () {
      final j = sampleStatementJson(ReportType.expected);
      expect(ReportStatement.fromJson(j).show, ExpectedShow.all);
      expect(
        ReportStatement.fromJson({...j, 'show': 'unpaid'}).show,
        ExpectedShow.unpaid,
      );
    });

    test('the period line says the filter (All says nothing)', () {
      final j = sampleStatementJson(ReportType.expected);
      String period(String? show) => reportPeriod(
        ReportPdfInput(
          type: ReportType.expected,
          lender: 'Ramesh Traders',
          generatedAt: DateTime(2027, 1, 31),
          statement: ReportStatement.fromJson({...j, 'show': ?show}),
        ),
      );
      expect(period(null), '1 Jan 2027 to 31 Jan 2027');
      expect(period('paid'), '1 Jan 2027 to 31 Jan 2027 · Paid only');
      expect(period('unpaid'), '1 Jan 2027 to 31 Jan 2027 · Unpaid only');
    });
  });

  group('R3 HTTP', () {
    late FakeAdapter adapter;
    late ReportsRepositoryImpl repo;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      adapter = FakeAdapter(
        (o) => (
          200,
          {
            'success': true,
            'data': {'statement': sampleStatementJson(ReportType.expected)},
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter;
      repo = ReportsRepositoryImpl(
        DioClient(storage: SecureStorage(), dio: dio),
      );
    });

    Future<Map<String, dynamic>> ask(ReportType type, ExpectedShow show) async {
      await repo.statement(
        type,
        from: DateTime(2027, 1, 1),
        to: DateTime(2027, 1, 31),
        show: show,
      );
      return adapter.requests.last.queryParameters;
    }

    test('show is sent for Paid / Unpaid on expected only', () async {
      expect(
        (await ask(ReportType.expected, ExpectedShow.unpaid))['show'],
        'unpaid',
      );
      expect(
        (await ask(ReportType.expected, ExpectedShow.paid))['show'],
        'paid',
      );
      expect(
        (await ask(ReportType.expected, ExpectedShow.all)),
        isNot(contains('show')),
      );
      expect(
        (await ask(ReportType.collection, ExpectedShow.unpaid)),
        isNot(contains('show')),
      );
    });
  });

  group('R3 Download reports page', () {
    late List<String> shared;

    Future<FakeReportsRepository> pumpPage(
      WidgetTester tester,
      ReportType type,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      shared = [];
      final repo = FakeReportsRepository();
      pw.Font font(String f) => pw.Font.ttf(
        ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
      );
      await tester.pumpWidget(
        RepositoryProvider<ReportsRepository>.value(
          value: repo,
          child: MaterialApp(
            theme: AppTheme.light,
            home: ReportPdfPage(
              lender: 'Ramesh Traders',
              initialType: type,
              today: DateTime(2027, 1, 20),
              fonts: () async => (
                regular: font('Roboto-Regular.ttf'),
                bold: font('Roboto-Bold.ttf'),
              ),
              share: (bytes, name, format) async => shared.add(name),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    Future<void> tapKey(WidgetTester tester, String key) async {
      final f = find.byKey(ValueKey(key));
      await tester.scrollUntilVisible(
        f,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<void> make(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(find.textContaining('and share'));
        for (var i = 0; i < 50 && shared.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
    }

    testWidgets('Expected: All is chosen; Unpaid asks for unpaid', (
      tester,
    ) async {
      final repo = await pumpPage(tester, ReportType.expected);
      await tester.scrollUntilVisible(
        find.byKey(const ValueKey('report-show-unpaid')),
        200,
        scrollable: find.byType(Scrollable).first,
      );
      for (final s in ExpectedShow.values) {
        expect(find.byKey(ValueKey('report-show-${s.name}')), findsOneWidget);
      }
      final all = tester.widget<ChoiceChip>(
        find.byKey(const ValueKey('report-show-all')),
      );
      expect(all.selected, isTrue);
      await tapKey(tester, 'report-show-unpaid');
      expect(
        find.text('EMIs with money still left, part-paid included.'),
        findsOneWidget,
      );
      await make(tester);
      expect(repo.showAsked.last, ExpectedShow.unpaid);
      expect(shared, hasLength(1));
    });

    Future<void> tapType(WidgetTester tester, String title) async {
      final f = find.text(title);
      // The report list is above the chips: back to the top first.
      await tester.drag(find.byType(Scrollable).first, const Offset(0, 3000));
      await tester.pumpAndSettle();
      await tester.scrollUntilVisible(
        f,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(f);
      await tester.pumpAndSettle();
      await tester.tap(f);
      await tester.pumpAndSettle();
    }

    Future<bool> selected(WidgetTester tester, String key) async {
      final f = find.byKey(ValueKey(key));
      await tester.scrollUntilVisible(
        f,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      return tester.widget<ChoiceChip>(f).selected;
    }

    testWidgets('R1 overdue: All time first; Last month sends its dates', (
      tester,
    ) async {
      final repo = await pumpPage(tester, ReportType.overdue);
      expect(await selected(tester, 'report-range-allTime'), isTrue);
      await tapKey(tester, 'report-range-lastMonth');
      expect(
        find.text('Late EMIs that were due in this time.'),
        findsOneWidget,
      );
      await make(tester);
      expect(repo.statementCalls.last, (
        ReportType.overdue,
        DateTime(2026, 12),
        DateTime(2026, 12, 31),
      ));
    });

    testWidgets(
      'R1 interest / penalty start on All time; Expected never has it',
      (tester) async {
        await pumpPage(tester, ReportType.expected);
        expect(
          find.byKey(const ValueKey('report-range-allTime')),
          findsNothing,
        );
        expect(await selected(tester, 'report-range-thisMonth'), isTrue);
        await tapType(tester, 'Interest (by customer)');
        expect(await selected(tester, 'report-range-allTime'), isTrue);
        await tapType(tester, 'Penalty (by customer)');
        expect(await selected(tester, 'report-range-allTime'), isTrue);
        await tapKey(tester, 'report-range-thisYear');
        await tapType(tester, 'Interest (by customer)');
        expect(await selected(tester, 'report-range-thisYear'), isTrue); // kept
        await tapType(tester, 'Collection');
        expect(
          find.byKey(const ValueKey('report-range-allTime')),
          findsNothing,
        );
        expect(await selected(tester, 'report-range-thisYear'), isTrue);
      },
    );

    testWidgets('R1 interest with dates: sends them, and the scope', (
      tester,
    ) async {
      final repo = await pumpPage(tester, ReportType.interest);
      await tapKey(tester, 'report-range-thisMonth');
      await make(tester);
      expect(repo.statementCalls.last, (
        ReportType.interest,
        DateTime(2027, 1),
        DateTime(2027, 1, 31),
      ));
      expect(repo.allLoansAsked.last, isFalse);
    });

    testWidgets('R1 profit: time chips, no All time; Last 3 months', (
      tester,
    ) async {
      final repo = await pumpPage(tester, ReportType.kamai);
      expect(find.byKey(const ValueKey('report-range-allTime')), findsNothing);
      expect(find.text('All years'), findsNothing);
      await tapKey(tester, 'report-range-last3Months');
      await make(tester);
      expect(repo.kamaiRanges.last, (
        DateTime(2026, 11),
        DateTime(2027, 1, 31),
      ));
    });

    testWidgets('other reports have no Paid / Unpaid chips', (tester) async {
      await pumpPage(tester, ReportType.collection);
      expect(find.byKey(const ValueKey('report-show-paid')), findsNothing);
    });
  });

  group('R1 models, HTTP and period line', () {
    late FakeAdapter adapter;
    late ReportsRepositoryImpl repo;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      adapter = FakeAdapter(
        (o) => (
          200,
          {
            'success': true,
            'data': {
              'kamai': {
                ...monthJson(2027),
                'period': 'range',
                'from': '2026-11-01',
                'to': '2027-01-31',
              },
            },
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter;
      repo = ReportsRepositoryImpl(
        DioClient(storage: SecureStorage(), dio: dio),
      );
    });

    test('profit with dates: from and to sent, no year', () async {
      final k = await repo.kamai(
        period: KamaiPeriod.month,
        year: 2027,
        from: DateTime(2026, 11),
        to: DateTime(2027, 1, 31),
      );
      expect(adapter.requests.last.queryParameters, {
        'period': 'month',
        'from': '2026-11-01',
        'to': '2027-01-31',
      });
      expect(k.from, DateTime(2026, 11));
      expect(
        reportPeriod(
          ReportPdfInput(
            type: ReportType.kamai,
            lender: 'Ramesh Traders',
            generatedAt: DateTime(2027, 1, 31),
            kamai: k,
          ),
        ),
        '1 Nov 2026 to 31 Jan 2027',
      );
      // Profit for one dealer (18 Dec 2026): the dealer is printed too.
      expect(
        reportPeriod(
          ReportPdfInput(
            type: ReportType.kamai,
            lender: 'Ramesh Traders',
            generatedAt: DateTime(2027, 1, 31),
            kamai: k,
            assignedToLabel: 'Sharma Motors',
          ),
        ),
        '1 Nov 2026 to 31 Jan 2027 · Assigned to: Sharma Motors',
      );
    });

    test('interest with dates: the dates, then open / all loans', () {
      final j = sampleStatementJson(ReportType.interest);
      String period(Map<String, dynamic> extra) => reportPeriod(
        ReportPdfInput(
          type: ReportType.interest,
          lender: 'Ramesh Traders',
          generatedAt: DateTime(2027, 1, 31),
          statement: ReportStatement.fromJson({...j, ...extra}),
        ),
      );
      expect(
        period({'from': '2026-12-01', 'to': '2026-12-31'}),
        '1 Dec 2026 to 31 Dec 2026 · Open loans',
      );
      expect(
        period({'from': null, 'to': null}),
        startsWith('Open loans · as of'),
      );
    });

    test('overdue with dates: a note says what is counted', () {
      final j = sampleStatementJson(ReportType.overdue);
      final t = reportTables(
        ReportPdfInput(
          type: ReportType.overdue,
          lender: 'Ramesh Traders',
          generatedAt: DateTime(2027, 1, 31),
          statement: ReportStatement.fromJson({
            ...j,
            'from': '2026-12-01',
            'to': '2026-12-31',
          }),
        ),
      );
      expect(t.period, '1 Dec 2026 to 31 Dec 2026');
      expect(t.note, contains('Only EMIs due in this time'));
    });
  });
}
