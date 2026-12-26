// Reports: "Assigned to" filter, and the Address / Assigned to / For columns
// (client requirement, 16 Dec 2026).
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
import 'package:hisabbook/features/reports/data/models/kamai_models.dart';
import 'package:hisabbook/features/reports/data/models/par_models.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/export/report_tables.dart';
import 'package:hisabbook/features/reports/presentation/pages/report_pdf_page.dart';
import 'package:pdf/widgets.dart' as pw;

import 'helpers/fake_adapter.dart';
import 'kamai_test.dart'
    show FakeReportsRepository, monthJson, parJson, sampleStatementJson;
import 'report_excel_test.dart' show cells;

import 'package:hisabbook/features/reports/export/xlsx_writer.dart';

String text(ReportCell c) => switch (c) {
  TextCell(:final text) => text,
  _ => c.toString(),
};

/// A statement whose first row is Ram's loan from Sharma Motors.
ReportStatement statementWithDealer(ReportType type) {
  final j = sampleStatementJson(type);
  final rows = [
    for (final (i, r) in (j['rows'] as List).indexed)
      {
        ...(r as Map<String, dynamic>),
        if (i == 0) 'assignedTo': 'Sharma Motors',
        if (i == 0) 'address': 'Rampur, Bareilly',
      },
  ];
  return ReportStatement.fromJson({...j, 'rows': rows});
}

void main() {
  group('tables', () {
    for (final type in ReportType.values.where((t) => t.isStatement)) {
      test('${type.api}: Address and Assigned to columns; every row fits', () {
        final t = reportTables(
          ReportPdfInput(
            type: type,
            lender: 'Ramesh Traders',
            generatedAt: DateTime(2027, 1, 31),
            statement: statementWithDealer(type),
          ),
        );
        final s = t.sections.single;
        final address = s.headers.indexOf('Address');
        final assigned = s.headers.indexOf('Assigned to');
        expect(address, greaterThan(0));
        expect(assigned, greaterThan(address));
        expect(s.headers.indexOf('For'), assigned - 1);
        for (final r in [...s.rows, ?s.total]) {
          expect(r.length, s.headers.length);
        }
        expect(text(s.rows.first[address]), 'Rampur, Bareilly');
        expect(text(s.rows.first[assigned]), 'Sharma Motors');
        // A loan with no dealer is the lender's own.
        expect(
          s.rows.where((r) => text(r[assigned]) == 'AK Finance'),
          isNotEmpty,
        );
      });
    }

    test('risk: Late loans show Address, For and Assigned to', () {
      final j = parJson();
      final items = [
        for (final (i, it) in (j['items'] as List).indexed)
          if (i == 0)
            {
              ...(it as Map<String, dynamic>),
              'loan': {
                ...(it['loan'] as Map<String, dynamic>),
                'assignedTo': 'Sharma Motors',
                'purpose': 'battery',
                'borrower': {
                  ...((it['loan'] as Map)['borrower'] as Map<String, dynamic>),
                  'address': 'Rampur, Bareilly',
                },
              },
            }
          else
            it,
      ];
      final t = reportTables(
        ReportPdfInput(
          type: ReportType.par,
          lender: 'Ramesh Traders',
          generatedAt: DateTime(2027, 1, 31),
          par: ParReport.fromJson({...j, 'items': items}),
        ),
      );
      final late = t.sections.last;
      expect(late.headers.take(6), [
        'Borrower',
        'Mobile',
        'Address',
        'Loan',
        'For',
        'Assigned to',
      ]);
      for (final r in late.rows) {
        expect(r.length, late.headers.length);
      }
      expect(late.rows.first.sublist(2, 6).map(text).toList()..removeAt(1), [
        'Rampur, Bareilly',
        'Battery',
        'Sharma Motors',
      ]);
      expect(text(late.rows.last[5]), 'AK Finance');
    });

    test('the filter is printed under the title', () {
      final input = ReportPdfInput(
        type: ReportType.lent,
        lender: 'Ramesh Traders',
        generatedAt: DateTime(2027, 1, 31),
        statement: statementWithDealer(ReportType.lent),
        assignedToLabel: 'Sharma Motors',
      );
      expect(
        reportPeriod(input),
        '1 Jan 2027 to 31 Jan 2027 · Assigned to: Sharma Motors',
      );
      final all = ReportPdfInput(
        type: ReportType.lent,
        lender: 'Ramesh Traders',
        generatedAt: DateTime(2027, 1, 31),
        statement: statementWithDealer(ReportType.lent),
      );
      expect(reportPeriod(all), '1 Jan 2027 to 31 Jan 2027');
    });

    test('Excel: dealer and address are text cells', () {
      final c = cells(
        buildReportXlsx(
          ReportPdfInput(
            type: ReportType.lent,
            lender: 'Ramesh Traders',
            generatedAt: DateTime(2027, 1, 31),
            statement: statementWithDealer(ReportType.lent),
          ),
        ),
      );
      final values = c.values.map((v) => v.value).toList();
      expect(
        values,
        containsAll([
          'Address',
          'Assigned to',
          'Rampur, Bareilly',
          'Sharma Motors',
          'AK Finance',
        ]),
      );
    });
  });

  group('HTTP', () {
    late FakeAdapter adapter;
    late ReportsRepositoryImpl repo;

    setUp(() {
      FlutterSecureStorage.setMockInitialValues({});
      adapter = FakeAdapter((o) {
        final data = switch (o.path) {
          '/loans/dealers' => {
            'dealers': [
              {'name': 'Gupta Auto', 'loans': 1},
              {'name': 'Sharma Motors', 'loans': 2},
            ],
          },
          '/reports/par' => {'par': parJson()},
          '/reports/kamai' => {'kamai': monthJson(2027)},
          _ => {'statement': sampleStatementJson(ReportType.lent)},
        };
        return (200, {'success': true, 'data': data});
      });
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter;
      repo = ReportsRepositoryImpl(
        DioClient(storage: SecureStorage(), dio: dio),
      );
    });

    test('statement and risk send assignedTo only when chosen', () async {
      await repo.statement(
        ReportType.lent,
        from: DateTime(2027, 1, 1),
        to: DateTime(2027, 1, 31),
        assignedTo: 'Sharma Motors',
      );
      expect(
        adapter.requests.last.queryParameters['assignedTo'],
        'Sharma Motors',
      );
      await repo.statement(
        ReportType.lent,
        from: DateTime(2027, 1, 1),
        to: DateTime(2027, 1, 31),
      );
      expect(
        adapter.requests.last.queryParameters.containsKey('assignedTo'),
        isFalse,
      );
      await repo.par(assignedTo: 'self');
      expect(adapter.requests.last.path, '/reports/par');
      expect(adapter.requests.last.queryParameters['assignedTo'], 'self');
      // Profit (18 Dec 2026): sent only when chosen.
      await repo
          .kamai(
            period: KamaiPeriod.month,
            from: DateTime(2027, 1, 1),
            to: DateTime(2027, 1, 31),
            assignedTo: 'Sharma Motors',
          );
      expect(adapter.requests.last.path, '/reports/kamai');
      expect(
        adapter.requests.last.queryParameters['assignedTo'],
        'Sharma Motors',
      );
    });

    test('dealers: the names from GET /loans/dealers', () async {
      expect(await repo.dealers(), ['Gupta Auto', 'Sharma Motors']);
      expect(adapter.requests.last.path, '/loans/dealers');
    });
  });

  group('Download reports page', () {
    late List<String> shared;

    Future<FakeReportsRepository> pumpPage(
      WidgetTester tester,
      ReportType type,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      shared = [];
      final repo = FakeReportsRepository()
        ..dealerNames = ['Gupta Auto', 'Sharma Motors'];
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

    Future<void> choose(WidgetTester tester, String option) async {
      final dropdown = find.byKey(const Key('report-assigned-to'));
      await tester.scrollUntilVisible(
        dropdown,
        200,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.ensureVisible(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(dropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text(option).last);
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

    testWidgets('a dealer chosen: the report asks for that dealer only', (
      tester,
    ) async {
      final repo = await pumpPage(tester, ReportType.collection);
      await choose(tester, 'Sharma Motors');
      await make(tester);
      expect(repo.assignedToAsked.single, 'Sharma Motors');
      expect(shared, hasLength(1));
    });

    testWidgets(
      'AK Finance asks for the own loans ("self"); All asks for everything',
      (tester) async {
        final repo = await pumpPage(tester, ReportType.par);
        await choose(tester, 'AK Finance');
        await make(tester);
        expect(repo.assignedToAsked.last, 'self');

        shared.clear();
        await tester.pump(const Duration(seconds: 10));
        await tester.pumpAndSettle();
        await choose(tester, 'All');
        await make(tester);
        expect(repo.assignedToAsked.last, isNull);
      },
    );

    testWidgets('Profit: a dealer chosen asks for that dealer (18 Dec 2026)', (
      tester,
    ) async {
      final repo = await pumpPage(tester, ReportType.kamai);
      await choose(tester, 'Sharma Motors');
      await make(tester);
      expect(repo.calls, isNotEmpty); // the profit report, not a statement
      expect(repo.statementCalls, isEmpty);
      expect(repo.assignedToAsked.last, 'Sharma Motors');
      expect(shared, hasLength(1));
    });

    testWidgets('Profit: AK Finance asks for the own loans ("self")', (
      tester,
    ) async {
      final repo = await pumpPage(tester, ReportType.kamai);
      await choose(tester, 'AK Finance');
      await make(tester);
      expect(repo.assignedToAsked.last, 'self');
    });
  });
}
