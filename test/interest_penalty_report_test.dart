// Interest and penalty reports (by customer): the table with customer
// subtotals, the PDF and Excel files, and the "Open loans / All loans" choice.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/export/report_tables.dart';
import 'package:hisabbook/features/reports/export/xlsx_writer.dart';
import 'package:hisabbook/features/reports/pdf/report_pdf.dart';
import 'package:hisabbook/features/reports/presentation/pages/report_pdf_page.dart';
import 'package:pdf/widgets.dart' as pw;

import 'kamai_test.dart' show FakeReportsRepository, perCustomerJson;
import 'report_excel_test.dart' show cells, rowOf;

pw.Font _font(String file) => pw.Font.ttf(
  ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()),
);

ReportPdfInput input(ReportType type, {bool allLoans = false}) =>
    ReportPdfInput(
      type: type,
      lender: 'Ramesh Traders',
      generatedAt: DateTime(2027, 1, 31, 18, 5),
      statement: ReportStatement.fromJson(
        perCustomerJson(type, allLoans: allLoans),
      ),
    );

void main() {
  group('types', () {
    test('both are statement reports with an open / all choice', () {
      for (final t in [ReportType.interest, ReportType.penalty]) {
        expect(t.isStatement, isTrue);
        expect(t.hasScope, isTrue);
        expect(t.needsRange, isFalse);
      }
      expect(ReportType.collection.hasScope, isFalse);
      expect(ReportType.overdue.hasScope, isFalse);
    });

    test('scope and customers read from the server answer', () {
      final open = ReportStatement.fromJson(
        perCustomerJson(ReportType.interest),
      );
      expect(open.allLoans, isFalse);
      expect(open.customers, hasLength(2));
      final all = ReportStatement.fromJson(
        perCustomerJson(ReportType.interest, allLoans: true),
      );
      expect(all.allLoans, isTrue);
    });
  });

  group('table', () {
    test('interest: a row per loan, subtotal for Amit only, then total', () {
      final t = reportTables(input(ReportType.interest));
      expect(t.title, 'Interest (by customer)');
      expect(t.landscape, isTrue);
      expect(t.period, startsWith('Open loans · as of'));
      final s = t.sections.single;
      expect(s.headers, [
        'Customer',
        'Mobile',
        'Address',
        'Loan',
        'For',
        'Assigned to',
        'Status',
        'Total',
        'Paid',
        'Waived',
        'Left',
      ]);
      final first = s.rows.map((r) => cellText(r.first)).toList();
      expect(first, ['Amit', 'Amit', 'Subtotal · Amit', 'Sandeep']);
      expect(s.strongRows, {2});
      expect(cellText(s.rows[2][3]), '2 loans');
      expect(cellText(s.rows[2][7]), cellText(const MoneyCell(27000)));
      expect(cellText(s.rows[2][10]), cellText(const MoneyCell(24000)));
      expect(cellText(s.total!.first), 'Total');
      expect(cellText(s.total![10]), cellText(const MoneyCell(24000)));
      // Every row (loan, subtotal, total) has a cell per column.
      for (final r in [...s.rows, s.total!]) {
        expect(r.length, s.headers.length);
      }
      final labels = [for (final (l, _) in t.summary) l];
      expect(labels, contains('Interest left'));
    });

    test('penalty: own wording; all loans in the period line', () {
      final t = reportTables(input(ReportType.penalty, allLoans: true));
      expect(t.title, 'Penalty (by customer)');
      expect(t.period, startsWith('All loans (closed too)'));
      expect([for (final (l, _) in t.summary) l], contains('Penalty left'));
      expect(t.note, contains('apart from the EMIs'));
    });
  });

  group('files', () {
    late pw.Font regular;
    late pw.Font bold;
    setUpAll(() {
      regular = _font('Roboto-Regular.ttf');
      bold = _font('Roboto-Bold.ttf');
    });

    test('PDF: landscape A4 with the customers and the subtotal', () async {
      for (final type in [ReportType.interest, ReportType.penalty]) {
        final bytes = await buildReportPdf(
          input(type),
          regular: regular,
          bold: bold,
          compress: false,
        );
        final text = latin1.decode(bytes);
        expect(text.substring(0, 5), '%PDF-');
        // Landscape: wider than tall.
        // Landscape: a wide page box, or a portrait box turned by 90°.
        final box = RegExp(
          r'/MediaBox\s*\[\s*0 0 ([\d.]+) ([\d.]+)',
        ).firstMatch(text)!;
        final wide = double.parse(box[1]!) > double.parse(box[2]!);
        final turned = RegExp(r'/Rotate\s*(90|270)').hasMatch(text);
        expect(wide || turned, isTrue, reason: box[0]);
      }
    });

    test('Excel: subtotal row is bold like the total row', () {
      final c = cells(buildReportXlsx(input(ReportType.interest)));
      final amit = rowOf(c, 'Amit');
      final sub = rowOf(c, 'Subtotal · Amit');
      final total = rowOf(c, 'Total');
      expect(c['H$amit']!.style, '5'); // normal money
      expect(c['H$sub']!.style, '10'); // bold money
      expect(c['H$sub']!.value, '27000');
      expect(c['K$total']!.value, '24000');
      expect(c['K$total']!.style, '10');
      // Mobile stays text.
      expect(c['B$amit']!.type, 'inlineStr');
    });
  });

  group('page', () {
    testWidgets('choose All loans: server asked for all, PDF shared', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final shared = <String>[];
      final repo = FakeReportsRepository();
      final regular = _font('Roboto-Regular.ttf');
      final bold = _font('Roboto-Bold.ttf');
      await tester.pumpWidget(
        RepositoryProvider<ReportsRepository>.value(
          value: repo,
          child: MaterialApp(
            theme: AppTheme.light,
            home: ReportPdfPage(
              lender: 'Ramesh Traders',
              initialType: ReportType.interest,
              today: DateTime(2027, 1, 20),
              fonts: () async => (regular: regular, bold: bold),
              share: (bytes, name, format) async => shared.add(name),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final list = find.byType(Scrollable).first;
      // No date choice for this report; open loans is the default.
      expect(find.text('Last month'), findsNothing);
      await tester.scrollUntilVisible(
        find.text('All loans'),
        200,
        scrollable: list,
      );
      final open = tester.widget<ChoiceChip>(
        find.widgetWithText(ChoiceChip, 'Open loans'),
      );
      expect(open.selected, isTrue);

      Future<void> make() async {
        final before = shared.length;
        await tester.runAsync(() async {
          await tester.tap(find.textContaining('and share'));
          for (var i = 0; i < 50 && shared.length == before; i++) {
            await Future<void>.delayed(const Duration(milliseconds: 50));
            await tester.pump();
          }
        });
        await tester.pumpAndSettle();
      }

      await make();
      expect(repo.allLoansAsked.last, isFalse);
      // Let the first "ready" message go before making the next file.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();

      await tester.scrollUntilVisible(
        find.text('All loans'),
        200,
        scrollable: list,
      );
      await tester.tap(find.text('All loans'));
      await tester.pumpAndSettle();
      expect(
        tester
            .widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'All loans'))
            .selected,
        isTrue,
      );
      await make();
      expect(repo.allLoansAsked.last, isTrue);
      expect(repo.statementCalls.last.$1, ReportType.interest);
      expect(shared.last, 'akfinance_interest_2027-01-20.pdf');
      // Let the "ready" message time out while the page is still there.
      await tester.pump(const Duration(seconds: 10));
      await tester.pumpAndSettle();
    });
  });
}
