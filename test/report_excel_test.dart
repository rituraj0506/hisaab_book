// Excel export: the .xlsx file (a zip of XML parts) for all six reports, real
// numbers and dates in the cells, and the Download reports page in Excel mode.
import 'dart:convert';
import 'dart:typed_data';

import 'package:archive/archive.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/reports/data/models/employee_collection_models.dart';
import 'package:hisabbook/features/reports/data/models/kamai_models.dart';
import 'package:hisabbook/features/reports/data/models/par_models.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/export/report_tables.dart';
import 'package:hisabbook/features/reports/export/xlsx_writer.dart';
import 'package:hisabbook/features/reports/pdf/report_pdf.dart'
    show reportFileName;
import 'package:hisabbook/features/reports/presentation/pages/report_pdf_page.dart';
import 'package:xml/xml.dart';

import 'kamai_test.dart'
    show FakeReportsRepository, employeeCollectionsJson, monthJson, parJson, sampleStatementJson;

ReportPdfInput inputFor(
  ReportType type, {
  int rows = 2,
  Map<String, dynamic>? statement,
}) => ReportPdfInput(
  type: type,
  lender: 'Ramesh Traders',
  generatedAt: DateTime(2027, 1, 31, 18, 5),
  statement: type.isStatement
      ? ReportStatement.fromJson(
          statement ?? sampleStatementJson(type, rows: rows),
        )
      : null,
employees: type == ReportType.employees ? EmployeeCollections.fromJson(employeeCollectionsJson(who: 'all')) : null,
    par: type == ReportType.par ? ParReport.fromJson(parJson()) : null,
  kamai: type == ReportType.kamai
      ? KamaiReport.fromJson(monthJson(2027))
      : null,
);

/// The parts of an .xlsx, as text.
Map<String, String> unzip(Uint8List bytes) => {
  for (final f in ZipDecoder().decodeBytes(bytes).files)
    f.name: utf8.decode(f.content as List<int>),
};

/// Cells of the sheet: "A1" -> (style, type, value text).
Map<String, ({String style, String? type, String value})> cells(
  Uint8List bytes,
) {
  final sheet = XmlDocument.parse(unzip(bytes)['xl/worksheets/sheet1.xml']!);
  return {
    for (final c in sheet.findAllElements('c'))
      c.getAttribute('r')!: (
        style: c.getAttribute('s') ?? '0',
        type: c.getAttribute('t'),
        value: c.getAttribute('t') == 'inlineStr'
            ? c.findAllElements('t').map((t) => t.innerText).join()
            : (c.getElement('v')?.innerText ?? ''),
      ),
  };
}

/// Row number whose column A holds [text].
int rowOf(
  Map<String, ({String style, String? type, String value})> c,
  String text,
) => int.parse(
  c.entries
      .firstWhere(
        (e) => e.key.startsWith(RegExp(r'A\d')) && e.value.value == text,
      )
      .key
      .substring(1),
);

void main() {
  group('helpers', () {
    test('column names', () {
      expect([0, 1, 25, 26, 27, 51, 52, 701, 702].map(columnName), [
        'A',
        'B',
        'Z',
        'AA',
        'AB',
        'AZ',
        'BA',
        'ZZ',
        'AAA',
      ]);
    });

    test('dates are Excel day numbers', () {
      expect(excelDate(DateTime(1900, 3, 1)), 61);
      expect(excelDate(DateTime(2025, 1, 1)), 45658);
      expect(
        excelDate(DateTime(2027, 1, 10, 23, 59)),
        excelDate(DateTime(2027, 1, 10)),
      ); // time ignored
    });

    test('sheet names: no forbidden characters, at most 31 long', () {
      expect(sheetName('Overdue (late loans)'), 'Overdue (late loans)');
      expect(sheetName('A/B: C?'), 'A B  C');
      expect(sheetName('x' * 40).length, 31);
    });

    test('text is escaped for XML; control characters dropped', () {
      expect(
        xmlText('Shah & Sons <A> "x"'),
        'Shah &amp; Sons &lt;A&gt; &quot;x&quot;',
      );
      expect(xmlText('a\u0001b'), 'ab');
    });
  });

  group('xlsx file', () {
    for (final type in ReportType.values) {
      test('${type.title}: a valid workbook with one sheet', () {
        final bytes = buildReportXlsx(inputFor(type));
        expect(latin1.decode(bytes.sublist(0, 2)), 'PK'); // a zip
        final parts = unzip(bytes);
        expect(parts.keys.toSet(), {
          '[Content_Types].xml',
          '_rels/.rels',
          'xl/workbook.xml',
          'xl/_rels/workbook.xml.rels',
          'xl/styles.xml',
          'xl/worksheets/sheet1.xml',
        });
        for (final xml in parts.values) {
          expect(
            () => XmlDocument.parse(xml),
            returnsNormally,
          ); // every part is well-formed
        }
        final sheet = XmlDocument.parse(parts['xl/workbook.xml']!)
            .findAllElements('sheet')
            .single;
        expect(sheet.getAttribute('name'), sheetName(type.title));
        final c = cells(bytes);
        expect(c['A1']!.value, type.title);
        expect(c['A2']!.value, 'Ramesh Traders');
      });
    }

    test('lender line: name and mobile on PDF and Excel; just the name without one', () {
      ReportPdfInput withMobile(String? m) =>
          ReportPdfInput(type: ReportType.collection, lender: 'Ramesh Traders', lenderMobile: m, generatedAt: DateTime(2027));
      expect(withMobile('9876543210').lenderLine, 'Ramesh Traders · Mobile: 9876543210');
      expect(withMobile(null).lenderLine, 'Ramesh Traders');
      expect(withMobile('  ').lenderLine, 'Ramesh Traders');
    });

    test('styles: as many cell formats as the writer uses', () {
      final styles = XmlDocument.parse(
        unzip(
          buildReportXlsx(inputFor(ReportType.collection)),
        )['xl/styles.xml']!,
      );
      final xfs = styles.findAllElements('cellXfs').single;
      expect(
        int.parse(xfs.getAttribute('count')!),
        xfs.findElements('xf').length,
      );
      final used = cells(buildReportXlsx(inputFor(ReportType.collection)))
          .values
          .map((v) => int.parse(v.style));
      expect(used.every((s) => s < xfs.findElements('xf').length), isTrue);
    });

    test('collection: money and dates are numbers, mobile stays text, total row adds up', () {
      final bytes = buildReportXlsx(inputFor(ReportType.collection));
      final c = cells(bytes);
      final header = rowOf(c, 'Date');
      expect(
        [for (final col in 'ABCDEFGHIJKLMN'.split('')) c['$col$header']!.value],
        [
          'Date',
          'Borrower',
          'Mobile',
          'Address', // short (16 Dec 2026)
          'Loan',
          'For', // purpose / vehicle no. (11 Dec 2026)
          'Assigned to', // AK Finance or the dealer (16 Dec 2026)
          'Mode',
          'Received',
          'Principal',
          'Interest',
          'Penalty',
          'Charges',
          'Discount',
        ],
      );
      final first = header + 1;
      expect(c['A$first']!.type, isNull); // a number …
      expect(c['A$first']!.value, '${excelDate(DateTime(2027, 1, 10))}');
      expect(c['A$first']!.style, '6'); // … shown as a date
      expect(c['B$first']!.value, 'Amit');
      expect(c['G$first']!.value, 'AK Finance');
      expect(c['H$first']!.value, 'UPI');
      expect(c['I$first']!.type, isNull);
      expect(c['I$first']!.value, '9833.33');
      expect(c['I$first']!.style, '5');
      final total = rowOf(c, 'Total');
      expect(c['I$total']!.value, '19666.66');
      expect(c['I$total']!.style, '10');
    });

    test('expected repayments: mobile number kept as text (no 9.87E+09)', () {
      final c = cells(buildReportXlsx(inputFor(ReportType.expected)));
      final first = rowOf(c, 'Due on') + 1;
      expect(c['C$first']!.type, 'inlineStr');
      expect(c['C$first']!.value, '9876543210');
      expect(c['I$first']!.value, '1'); // kisht no as a number
    });

    test('summary values are numbers next to their labels', () {
      final c = cells(buildReportXlsx(inputFor(ReportType.collection)));
      final r = rowOf(c, 'Received');
      expect(c['B$r']!.value, '19666.66');
      expect(c['B$r']!.style, '12');
    });

    test('PAR: three tables and percentages as numbers', () {
      final c = cells(buildReportXlsx(inputFor(ReportType.par)));
      // Headings of the 2nd and 3rd table (the 1st needs none), each once.
      expect(
        c.values.where((v) => ['Late by days', 'Late loans'].contains(v.value)),
        hasLength(2),
      );
      expect(
        c.values.where((v) => v.value == 'PAR'),
        hasLength(1),
      ); // header cell only
      final par1 = c.entries
          .firstWhere((e) => e.value.value == 'PAR 1+' && e.key.startsWith('A'))
          .key
          .substring(1);
      expect(c['B$par1']!.value, '60');
      expect(c['B$par1']!.style, '14'); // bold percent
    });

    test('Kamai: 12 months and a total', () {
      final c = cells(buildReportXlsx(inputFor(ReportType.kamai)));
      final head = rowOf(c, 'Month');
      expect(c['A${head + 1}']!.value, 'Jan 2027');
      expect(c['A${head + 12}']!.value, 'Dec 2027');
      expect(c['A${head + 13}']!.value, 'Total');
      expect(c['E${head + 13}']!.value, '7500');
    });

    test('money is written to 2 decimals (no 29499.989999999998)', () {
      expect(
        [n2(29499.989999999998), n2(0.1 + 0.2), n2(5), n2(9833.33)],
        [29499.99, 0.3, 5, 9833.33],
      );
      final c = cells(buildReportXlsx(inputFor(ReportType.expected, rows: 3)));
      final total = rowOf(c, 'Total');
      expect(c['J$total']!.value, '29499.99');
    });

    test(
      'the Kamai report is called Profit everywhere (title, sheet, file name)',
      () {
        expect(ReportType.kamai.title, 'Profit');
        final t = reportTables(inputFor(ReportType.kamai));
        expect(t.title, 'Profit');
        expect(t.summary.first.$1, 'Profit');
        expect(t.sections.single.headers, contains('Profit'));
        expect(t.note, isNot(contains('kamai')));
        expect(
          reportFileName(
            ReportType.kamai,
            DateTime(2027, 1, 5),
            extension: 'xlsx',
          ),
          'akfinance_profit_2027-01-05.xlsx',
        );
        expect(
          cells(buildReportXlsx(inputFor(ReportType.kamai)))['A1']!.value,
          'Profit',
        );
      },
    );

    test('names with & < > survive', () {
      final json = sampleStatementJson(ReportType.overdue, rows: 1);
      (json['rows'] as List).first['borrower'] = 'Shah & Sons <Old>';
      final c = cells(
        buildReportXlsx(inputFor(ReportType.overdue, statement: json)),
      );
      expect(c.values.any((v) => v.value == 'Shah & Sons <Old>'), isTrue);
    });

    test('nothing in the time: says so', () {
      final c = cells(buildReportXlsx(inputFor(ReportType.lent, rows: 0)));
      expect(c.values.any((v) => v.value == 'Nothing in this time.'), isTrue);
    });

    test('PDF and Excel come from the same tables', () {
      final t = reportTables(inputFor(ReportType.lent));
      final c = cells(buildReportXlsx(inputFor(ReportType.lent)));
      final head = rowOf(c, 'Date');
      for (final (i, h) in t.sections.single.headers.indexed) {
        expect(c['${columnName(i)}$head']!.value, h);
      }
    });
  });

  group('Download reports page in Excel mode', () {
    testWidgets('choose Excel: an .xlsx is shared, with the Excel type', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final shared = <(Uint8List, String, ReportFormat)>[];
      final repo = FakeReportsRepository();
      await tester.pumpWidget(
        RepositoryProvider<ReportsRepository>.value(
          value: repo,
          child: MaterialApp(
            theme: AppTheme.light,
            home: ReportPdfPage(
              lender: 'Ramesh Traders',
              lenderMobile: '9876543210',
              today: DateTime(2027, 1, 20),
              share: (bytes, name, format) async =>
                  shared.add((bytes, name, format)),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Make PDF and share'), findsOneWidget);
      await tester.tap(find.text('Excel'));
      await tester.pumpAndSettle();
      expect(
        find.text('Excel: amounts and dates you can add up, sort and filter.'),
        findsOneWidget,
      );
      await tester.tap(find.text('Make Excel and share'));
      await tester.pumpAndSettle();

      expect(repo.statementCalls.single.$1, ReportType.collection);
      final (bytes, name, format) = shared.single;
      expect(name, 'akfinance_collection_2027-01-20.xlsx');
      expect(format, ReportFormat.excel);
      // The lender's mobile under the title, so the file can be used to call.
      expect(cells(bytes)['A2']!.value, 'Ramesh Traders · Mobile: 9876543210');
      expect(
        format.mimeType,
        'application/vnd.openxmlformats-officedocument.spreadsheetml.sheet',
      );
      expect(cells(bytes)['A1']!.value, 'Collection');
      expect(find.text('Collection Excel is ready'), findsOneWidget);
    });
  });
}
