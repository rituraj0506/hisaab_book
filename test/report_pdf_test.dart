// Step 11 (Flutter) — report PDFs: models, HTTP, the PDF builder for all six
// reports, the Download reports page (choose, make, share).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/reports/data/models/employee_collection_models.dart';
import 'package:hisabbook/features/reports/data/models/kamai_models.dart';
import 'package:hisabbook/features/reports/data/models/par_models.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/pdf/report_pdf.dart';
import 'package:hisabbook/features/reports/presentation/pages/report_pdf_page.dart';
import 'package:pdf/widgets.dart' as pw;

import 'helpers/fake_adapter.dart';
import 'kamai_test.dart'
    show
        FakeReportsRepository,
        employeeCollectionsJson,
        monthJson,
        parJson,
        sampleStatementJson,
        yearJson;

late pw.Font regular;
late pw.Font bold;

pw.Font _font(String file) => pw.Font.ttf(
  ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()),
);

/// Pages in a PDF made with compress: false.
int pageCount(Uint8List bytes) =>
    RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length;

Future<Uint8List> build(ReportType type, {int rows = 2}) => buildReportPdf(
  ReportPdfInput(
    type: type,
    lender: 'Ramesh Traders',
    generatedAt: DateTime(2027, 1, 31, 18, 5),
    statement: type.isStatement
        ? ReportStatement.fromJson(sampleStatementJson(type, rows: rows))
        : null,
    employees: type == ReportType.employees
        ? EmployeeCollections.fromJson(employeeCollectionsJson(who: 'all'))
        : null,
    par: type == ReportType.par ? ParReport.fromJson(parJson()) : null,
    kamai: type == ReportType.kamai
        ? KamaiReport.fromJson(monthJson(2027))
        : null,
  ),
  regular: regular,
  bold: bold,
  compress: false,
);

void main() {
  setUpAll(() {
    regular = _font('Roboto-Regular.ttf');
    bold = _font('Roboto-Bold.ttf');
  });

  group('models and HTTP', () {
    test('statement from JSON; which reports need a range', () {
      final s = ReportStatement.fromJson(
        sampleStatementJson(ReportType.collection),
      );
      expect(s.type, ReportType.collection);
      expect(s.from, DateTime(2027, 1, 1));
      expect(s.rows, hasLength(2));
      expect(s.totals['byMode'], isA<Map>());
      final o = ReportStatement.fromJson(
        sampleStatementJson(ReportType.overdue),
      );
      expect([o.from, o.to], [null, null]);
      expect(ReportType.values.where((t) => t.needsRange), [
        ReportType.expected,
        ReportType.collection,
        ReportType.lent,
      ]);
      expect(ReportType.values.where((t) => t.isStatement), hasLength(6));
    });

    test('GET /reports/statement: type, from, to (overdue: dates optional, 18 Dec 2026)', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final adapter = FakeAdapter(
        (o) => (
          200,
          {
            'success': true,
            'data': {
              'statement': sampleStatementJson(
                ReportType.values.firstWhere(
                  (t) => t.api == o.queryParameters['type'],
                ),
              ),
            },
          },
        ),
      );
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter;
      final repo = ReportsRepositoryImpl(
        DioClient(storage: SecureStorage(), dio: dio),
      );
      await repo.statement(
        ReportType.lent,
        from: DateTime(2027, 1, 1),
        to: DateTime(2027, 1, 31),
      );
      expect(adapter.requests.last.path, '/reports/statement');
      expect(adapter.requests.last.queryParameters, {
        'type': 'lent',
        'from': '2027-01-01',
        'to': '2027-01-31',
      });
      await repo.statement(
        ReportType.overdue,
        from: DateTime(2027, 1, 1),
        to: DateTime(2027, 1, 31),
      );
      expect(adapter.requests.last.queryParameters, {
        'type': 'overdue',
        'from': '2027-01-01',
        'to': '2027-01-31',
      });
      await repo.statement(ReportType.overdue);
      expect(adapter.requests.last.queryParameters, {'type': 'overdue'});
    });

    test('a report of more than 20 pages is made', () async {
      final bytes = await build(ReportType.expected, rows: 900);
      expect(pageCount(bytes), greaterThan(20));
    });

    test('ranges and file name', () {
      final today = DateTime(2027, 1, 20);
      expect(
        ReportRange.thisMonth.range(today),
        DateTimeRange(start: DateTime(2027, 1, 1), end: DateTime(2027, 1, 31)),
      );
      expect(
        ReportRange.lastMonth.range(today),
        DateTimeRange(
          start: DateTime(2026, 12, 1),
          end: DateTime(2026, 12, 31),
        ),
      );
      expect(
        ReportRange.last3Months.range(today),
        DateTimeRange(start: DateTime(2026, 11, 1), end: DateTime(2027, 1, 31)),
      );
      expect(
        ReportRange.thisYear.range(today),
        DateTimeRange(start: DateTime(2027, 1, 1), end: DateTime(2027, 12, 31)),
      );
      expect(ReportRange.custom.range(today), isNull);
      expect(
        reportFileName(ReportType.collection, DateTime(2027, 1, 5)),
        'akfinance_collection_2027-01-05.pdf',
      );
    });
  });

  group('PDF builder', () {
    for (final type in ReportType.values) {
      test('${type.title}: a real PDF', () async {
        final bytes = await build(type);
        expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
        expect(bytes.length, greaterThan(2000));
        // By employee has four tables: totals, received, waiting, rejected.
        expect(pageCount(bytes), type == ReportType.employees ? 2 : 1);
      });
    }

    test('long reports run over several pages (header row repeats)', () async {
      final bytes = await build(ReportType.collection, rows: 120);
      expect(pageCount(bytes), greaterThan(2));
    });

    test('nothing in the time: still a PDF that says so', () async {
      final bytes = await build(ReportType.expected, rows: 0);
      expect(pageCount(bytes), 1);
    });

    test('Kamai by year and PAR with an empty book also work', () async {
      final year = await buildReportPdf(
        ReportPdfInput(
          type: ReportType.kamai,
          lender: 'R',
          generatedAt: DateTime(2027),
          kamai: KamaiReport.fromJson(yearJson()),
        ),
        regular: regular,
        bold: bold,
      );
      expect(year.length, greaterThan(1000));
      final emptyPar = await buildReportPdf(
        ReportPdfInput(
          type: ReportType.par,
          lender: 'R',
          generatedAt: DateTime(2027),
          par: ParReport.fromJson(const {
            'loanBook': {'amount': 0, 'count': 0},
            'par': [],
            'buckets': [],
            'items': [],
          }),
        ),
        regular: regular,
        bold: bold,
      );
      expect(emptyPar.length, greaterThan(1000));
    });
  });

  group('Download reports page', () {
    late List<(Uint8List, String)> shared;

    Future<FakeReportsRepository> pumpPage(
      WidgetTester tester, {
      ReportType type = ReportType.collection,
    }) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      shared = [];
      final repo = FakeReportsRepository();
      await tester.pumpWidget(
        RepositoryProvider<ReportsRepository>.value(
          value: repo,
          child: MaterialApp(
            theme: AppTheme.light,
            home: ReportPdfPage(
              lender: 'Ramesh Traders',
              initialType: type,
              today: DateTime(2027, 1, 20),
              fonts: () async => (regular: regular, bold: bold),
              share: (bytes, name, format) async => shared.add((bytes, name)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    Future<void> see(WidgetTester tester, Finder f) => tester
        .scrollUntilVisible(f, 200, scrollable: find.byType(Scrollable).first);

    Future<void> make(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(find.textContaining('and share'));
        // Let the PDF build finish (real async work).
        for (var i = 0; i < 50 && shared.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
    }

    testWidgets('lists every report; this month by default', (tester) async {
      await pumpPage(tester);
      for (final t in ReportType.values) {
        await see(tester, find.text(t.title));
        expect(find.text(t.title), findsOneWidget);
      }
      await see(tester, find.text('1 Jan 2027 to 31 Jan 2027'));
      expect(find.text('1 Jan 2027 to 31 Jan 2027'), findsOneWidget);
    });

    testWidgets(
      'collection, last month: asks the server for those dates and shares the PDF',
      (tester) async {
        final repo = await pumpPage(tester);
        await see(tester, find.text('Last month'));
        await tester.ensureVisible(find.text('Last month'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Last month'));
        await tester.pumpAndSettle();
        await see(tester, find.text('1 Dec 2026 to 31 Dec 2026'));
        expect(find.text('1 Dec 2026 to 31 Dec 2026'), findsOneWidget);
        await make(tester);
        expect(repo.statementCalls.single, (
          ReportType.collection,
          DateTime(2026, 12, 1),
          DateTime(2026, 12, 31),
        ));
        expect(shared.single.$2, 'akfinance_collection_2027-01-20.pdf');
        expect(latin1.decode(shared.single.$1.sublist(0, 5)), '%PDF-');
        expect(find.text('Collection PDF is ready'), findsOneWidget);
      },
    );

    testWidgets('overdue: All time by default (no dates sent), 18 Dec 2026', (
      tester,
    ) async {
      final repo = await pumpPage(tester, type: ReportType.overdue);
      await see(tester, find.text('All time, as of today, 20 Jan 2027.'));
      expect(find.text('All time, as of today, 20 Jan 2027.'), findsOneWidget);
      await make(tester);
      expect(repo.statementCalls.single.$1, ReportType.overdue);
      expect(repo.statementCalls.single.$2, isNull);
      expect(shared.single.$2, 'akfinance_overdue_2027-01-20.pdf');
    });

    testWidgets('PAR and Kamai use their own reports', (tester) async {
      final repo = await pumpPage(tester, type: ReportType.par);
      await make(tester);
      expect(repo.parCalls, hasLength(1));
      expect(repo.statementCalls, isEmpty);
      await tester.pump(
        const Duration(seconds: 5),
      ); // let the 'ready' snackbar go
      await tester.pumpAndSettle();

      await see(tester, find.text('Profit'));
      await tester.tap(find.text('Profit'));
      await tester.pumpAndSettle();
      // Profit uses the time chips (18 Dec 2026): This month by default.
      expect(find.text('All years'), findsNothing);
      shared.clear();
      await make(tester);
      expect(repo.kamaiRanges.last, (DateTime(2027, 1), DateTime(2027, 1, 31)));
      expect(shared.single.$2, 'akfinance_profit_2027-01-20.pdf');
    });

    testWidgets(
      'server error: says so, nothing shared; works on the next try',
      (tester) async {
        final repo = await pumpPage(tester);
        repo.statementFailWith = ApiException(
          'Server is down',
          statusCode: 500,
        );
        await tester.tap(find.textContaining('and share'));
        await tester.pumpAndSettle();
        await see(tester, find.text('Server is down'));
        expect(find.text('Server is down'), findsOneWidget);
        expect(shared, isEmpty);
        await make(tester);
        expect(shared, hasLength(1));
        expect(find.text('Server is down'), findsNothing);
      },
    );
  });
}
