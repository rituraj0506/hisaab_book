import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/theme/app_theme.dart';
import '../data/models/statement_models.dart';
import '../export/report_tables.dart';

export '../export/report_tables.dart' show ReportPdfInput;

/// Roboto from the app assets (it has the ₹ sign; the PDF default font does not).
Future<({pw.Font regular, pw.Font bold})> loadReportFonts() async => (
  regular: pw.Font.ttf(
    await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
  ),
  bold: pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Bold.ttf')),
);

/// "akfinance_collection_2027-01-31.pdf" (or .xlsx); with [person]
/// "akfinance_employees_suresh-kumar_2027-01-31.pdf".
String reportFileName(
  ReportType type,
  DateTime day, {
  String? person,
  String extension = 'pdf',
}) =>
    'akfinance_${type == ReportType.kamai ? 'profit' : type.api}${_slug(person)}_${day.year}-${_two(day.month)}-${_two(day.day)}.$extension';

/// "_suresh-kumar"; nothing for a name without Latin letters.
String _slug(String? name) {
  final s = (name ?? '')
      .toLowerCase()
      .replaceAll(RegExp('[^a-z0-9]+'), '-')
      .replaceAll(RegExp(r'^-|-$'), '');
  return s.isEmpty ? '' : '_$s';
}

/// "akfinance_risk_31-60_2027-01-31.pdf" (or .xlsx): one risk bucket's late loans.
String riskBucketFileName(
  String bucketKey,
  DateTime day, {
  String extension = 'pdf',
}) =>
    'akfinance_risk_${bucketKey.replaceAll('+', 'plus')}_${day.year}-${_two(day.month)}-${_two(day.day)}.$extension';

String _two(int n) => n.toString().padLeft(2, '0');

const _navy = PdfColor.fromInt(0xFF1E1B4B);
const _muted = PdfColor.fromInt(0xFF64748B);
const _line = PdfColor.fromInt(0xFFE2E8F0);
const _soft = PdfColor.fromInt(0xFFF1F0FF);

/// Builds the PDF bytes. [compress] false only in tests (so the file can be searched).
Future<Uint8List> buildReportPdf(
  ReportPdfInput input, {
  required pw.Font regular,
  required pw.Font bold,
  bool compress = true,
}) async {
  final tables = reportTables(input);
  final doc = pw.Document(
    compress: compress,
    title: '${tables.title} · AK Finance',
    author: input.lender,
    creator: 'AK Finance',
  );

  doc.addPage(
    pw.MultiPage(
      // The package stops at 20 pages in debug builds; a long report is fine.
      maxPages: 10000,
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      // A truly wide page for wide tables. (orientation: landscape would keep a
      // tall page and turn the text sideways, which reads badly on a phone.)
      pageFormat: tables.landscape
          ? PdfPageFormat.a4.landscape
          : PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 32),
      header: (context) => _header(input, tables, context),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Text(
          'AK Finance · ${tables.title} · page ${context.pageNumber} of ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 8, color: _muted),
        ),
      ),
      build: (context) => [
        _summary(tables.summary),
        if (tables.note != null)
          pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 10),
            child: pw.Text(
              tables.note!,
              style: const pw.TextStyle(fontSize: 8.5, color: _muted),
            ),
          ),
        for (final section in tables.sections) ...[
          if (section.heading != null)
            pw.Padding(
              padding: const pw.EdgeInsets.only(top: 6, bottom: 4),
              child: pw.Text(
                section.heading!,
                style: pw.TextStyle(
                  fontSize: 12,
                  fontWeight: pw.FontWeight.bold,
                ),
              ),
            ),
          _table(section),
          pw.SizedBox(height: 10),
        ],
      ],
    ),
  );
  return doc.save();
}

pw.Widget _header(
  ReportPdfInput input,
  ReportTables tables,
  pw.Context context,
) {
  if (context.pageNumber > 1) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Text(
        '${tables.title} · ${tables.period}',
        style: const pw.TextStyle(fontSize: 9, color: _muted),
      ),
    );
  }
  return pw.Container(
    margin: const pw.EdgeInsets.only(bottom: 14),
    padding: const pw.EdgeInsets.only(bottom: 10),
    decoration: const pw.BoxDecoration(
      border: pw.Border(bottom: pw.BorderSide(color: _navy, width: 1.5)),
    ),
    child: pw.Row(
      crossAxisAlignment: pw.CrossAxisAlignment.end,
      children: [
        pw.Expanded(
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Text(
                input.lenderLine,
                style: const pw.TextStyle(fontSize: 10, color: _muted),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                tables.title,
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                ),
              ),
              pw.Text(tables.period, style: const pw.TextStyle(fontSize: 10)),
            ],
          ),
        ),
        pw.Text(
          'Made on ${AppTheme.dateTime(input.generatedAt)}',
          style: const pw.TextStyle(fontSize: 8, color: _muted),
        ),
      ],
    ),
  );
}

/// Small summary boxes in one row.
pw.Widget _summary(List<(String, ReportCell)> items) => pw.Padding(
  padding: const pw.EdgeInsets.only(bottom: 12),
  child: pw.Row(
    children: [
      for (final (i, (label, value)) in items.indexed) ...[
        if (i > 0) pw.SizedBox(width: 8),
        pw.Expanded(
          child: pw.Container(
            padding: const pw.EdgeInsets.all(8),
            decoration: pw.BoxDecoration(
              color: _soft,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  label,
                  style: const pw.TextStyle(fontSize: 8, color: _muted),
                ),
                pw.SizedBox(height: 2),
                pw.Text(
                  cellText(value),
                  style: pw.TextStyle(
                    fontSize: 12,
                    fontWeight: pw.FontWeight.bold,
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    ],
  ),
);

/// Header row (repeats on every page), data rows, an optional bold total row.
pw.Widget _table(ReportSection section) {
  final right = section.numberColumns;
  pw.Widget cell(
    String text,
    int col, {
    bool head = false,
    bool strong = false,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 4),
    child: pw.Text(
      text,
      textAlign: right.contains(col) ? pw.TextAlign.right : pw.TextAlign.left,
      style: pw.TextStyle(
        fontSize: head ? 8 : 8.5,
        fontWeight: head || strong ? pw.FontWeight.bold : pw.FontWeight.normal,
        color: head ? PdfColors.white : null,
      ),
    ),
  );
  return pw.Table(
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(color: _line, width: 0.5),
    ),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _navy),
        repeat: true,
        children: [
          for (final (i, h) in section.headers.indexed) cell(h, i, head: true),
        ],
      ),
      if (section.rows.isEmpty)
        pw.TableRow(
          children: [
            for (var i = 0; i < section.headers.length; i++)
              cell(i == 0 ? 'Nothing in this time.' : '', i),
          ],
        ),
      for (final (ri, r) in section.rows.indexed)
        pw.TableRow(
          decoration: section.strongRows.contains(ri)
              ? const pw.BoxDecoration(color: _soft)
              : null,
          children: [
            for (final (i, v) in r.indexed)
              cell(cellText(v), i, strong: section.strongRows.contains(ri)),
          ],
        ),
      if (section.total != null)
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _soft),
          children: [
            for (final (i, v) in section.total!.indexed)
              cell(cellText(v), i, strong: true),
          ],
        ),
    ],
  );
}
