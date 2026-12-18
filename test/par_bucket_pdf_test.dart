// Risk: a download icon on each late "Late by days" bucket gives a PDF of only
// that bucket's loans (client requirement, 16 Dec 2026); an Excel icon next to
// it gives the same loans as an .xlsx file (client requirement, 18 Dec 2026).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/reports/data/models/par_models.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/export/report_tables.dart';
import 'package:hisabbook/features/reports/pdf/report_pdf.dart';
import 'package:hisabbook/features/reports/presentation/cubits/par_cubit.dart';
import 'package:hisabbook/features/reports/presentation/pages/par_view.dart';
import 'package:hisabbook/features/reports/presentation/pages/report_pdf_page.dart';
import 'package:pdf/widgets.dart' as pw;

import 'kamai_test.dart' show FakeReportsRepository, parJson;

pw.Font _font(String f) => pw.Font.ttf(
  ByteData.sublistView(File('assets/fonts/$f').readAsBytesSync()),
);

/// Only the late loans of [bucket], as the server sends them with ?bucket=.
ParReport bucketReport(String bucket) =>
    ParReport.fromJson(parJson(bucket: bucket));

void main() {
  group('table', () {
    test('one bucket: its title, a short summary and only its loans', () {
      final p = bucketReport('31-60');
      expect(p.items.map((i) => i.bucket).toSet(), {'31-60'});
      final t = reportTables(
        ReportPdfInput(
          type: ReportType.par,
          lender: 'Ramesh Traders',
          generatedAt: DateTime(2027, 4, 20),
          par: p,
          parBucket: (key: '31-60', label: '31–60 days'),
        ),
      );
      expect(t.title, 'Late loans · 31–60 days');
      expect(t.period, 'As of 20 Apr 2027');
      expect(
        [for (final (l, _) in t.summary) l],
        ['Loans', 'Late amount', 'Balance on these loans'],
      );
      final s = t.sections.single;
      expect(s.rows, hasLength(p.items.length));
      for (final r in s.rows) {
        expect(r.length, s.headers.length);
      }
      expect(
        s.headers,
        containsAllInOrder([
          'Borrower',
          'Address',
          'For',
          'Assigned to',
          'Days late',
        ]),
      );
    });

    test('file name: akfinance_risk_<bucket>_<date>.pdf', () {
      expect(
        riskBucketFileName('31-60', DateTime(2027, 4, 20)),
        'akfinance_risk_31-60_2027-04-20.pdf',
      );
      expect(
        riskBucketFileName('180+', DateTime(2027, 4, 20)),
        'akfinance_risk_180plus_2027-04-20.pdf',
      );
      expect(
        riskBucketFileName('31-60', DateTime(2027, 4, 20), extension: 'xlsx'),
        'akfinance_risk_31-60_2027-04-20.xlsx',
      );
    });
  });

  group('Risk screen', () {
    late List<(Uint8List, String)> shared;
    late List<ReportFormat> formats;

    Future<FakeReportsRepository> pump(WidgetTester tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      shared = [];
      formats = [];
      final repo = FakeReportsRepository();
      await tester.pumpWidget(
        RepositoryProvider<ReportsRepository>.value(
          value: repo,
          child: BlocProvider(
            create: (_) => ParCubit(repo)..load(),
            child: MaterialApp(
              theme: AppTheme.light,
              home: Scaffold(
                body: ParView(
                  fonts: () async => (
                    regular: _font('Roboto-Regular.ttf'),
                    bold: _font('Roboto-Bold.ttf'),
                  ),
                  share: (bytes, name, format) async {
                    shared.add((bytes, name));
                    formats.add(format);
                  },
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      return repo;
    }

    testWidgets('a download icon on late buckets with loans only', (
      tester,
    ) async {
      await pump(tester);
      for (final key in ['1-30', '31-60', '91-180']) {
        expect(
          find.byKey(ValueKey('par-download-$key')),
          findsOneWidget,
          reason: key,
        );
        expect(
          find.byKey(ValueKey('par-excel-$key')),
          findsOneWidget,
          reason: key,
        );
      }
      expect(find.byKey(const ValueKey('par-excel-current')), findsNothing);
      expect(find.byKey(const ValueKey('par-excel-61-90')), findsNothing);
      expect(
        find.byKey(const ValueKey('par-download-current')),
        findsNothing,
      ); // not late
      expect(
        find.byKey(const ValueKey('par-download-61-90')),
        findsNothing,
      ); // no loans
    });

    testWidgets('tap 31–60: asks for that bucket and shares its PDF', (
      tester,
    ) async {
      final repo = await pump(tester);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('par-download-31-60')));
        for (var i = 0; i < 50 && shared.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(repo.parCalls.last.$1, '31-60');
      expect(shared, hasLength(1));
      expect(shared.single.$2, startsWith('akfinance_risk_31-60_'));
      expect(latin1.decode(shared.single.$1.sublist(0, 5)), '%PDF-');
    });

    testWidgets('Excel icon on 31–60: shares an .xlsx of that bucket', (
      tester,
    ) async {
      final repo = await pump(tester);
      await tester.runAsync(() async {
        await tester.tap(find.byKey(const ValueKey('par-excel-31-60')));
        for (var i = 0; i < 50 && shared.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
      expect(repo.parCalls.last.$1, '31-60');
      expect(shared, hasLength(1));
      expect(shared.single.$2, startsWith('akfinance_risk_31-60_'));
      expect(shared.single.$2, endsWith('.xlsx'));
      expect(latin1.decode(shared.single.$1.sublist(0, 2)), 'PK'); // a zip
      expect(formats.single, ReportFormat.excel);
    });

    testWidgets('offline: a message, nothing shared', (tester) async {
      final repo = await pump(tester);
      repo.parFailWith = ApiException('No internet');
      await tester.tap(find.byKey(const ValueKey('par-download-1-30')));
      await tester.pumpAndSettle();
      expect(find.text('No internet'), findsOneWidget);
      expect(shared, isEmpty);
    });
  });
}
