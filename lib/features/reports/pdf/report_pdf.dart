import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/theme/app_theme.dart';
import '../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../data/models/kamai_models.dart';
import '../data/models/par_models.dart';
import '../data/models/statement_models.dart';

/// Everything one report PDF needs. Exactly one of [statement], [par], [kamai] is set.
class ReportPdfInput {
  const ReportPdfInput({
    required this.type,
    required this.lender,
    required this.generatedAt,
    this.statement,
    this.par,
    this.kamai,
  });

  final ReportType type;

  /// Shown at the top ("Ramesh Traders").
  final String lender;
  final DateTime generatedAt;
  final ReportStatement? statement;
  final ParReport? par;
  final KamaiReport? kamai;
}

/// Roboto from the app assets (it has the ₹ sign; the PDF default font does not).
Future<({pw.Font regular, pw.Font bold})> loadReportFonts() async => (
  regular: pw.Font.ttf(
    await rootBundle.load('assets/fonts/Roboto-Regular.ttf'),
  ),
  bold: pw.Font.ttf(await rootBundle.load('assets/fonts/Roboto-Bold.ttf')),
);

/// "hisabbook_collection_2027-01-31.pdf"
String reportFileName(ReportType type, DateTime day) =>
    'hisabbook_${type.api}_${day.year}-${_two(day.month)}-${_two(day.day)}.pdf';

String _two(int n) => n.toString().padLeft(2, '0');
String _d(Object? ymd) =>
    ymd is String && ymd.isNotEmpty ? AppTheme.date(DateTime.parse(ymd)) : '—';
String _money(Object? v) => inr((v as num?) ?? 0);
String _kind(Object? k) => switch (k) {
  'emi' => 'EMI',
  'one_time' => 'One-time',
  'byaj' => 'Byaj',
  _ => '',
};
String _mode(Object? m) => switch (m) {
  'upi' => 'UPI',
  'bank' => 'Bank',
  'other' => 'Other',
  _ => 'Cash',
};

const _navy = PdfColor.fromInt(0xFF1E1B4B);
const _muted = PdfColor.fromInt(0xFF64748B);
const _line = PdfColor.fromInt(0xFFE2E8F0);
const _soft = PdfColor.fromInt(0xFFF1F0FF);

/// Builds the PDF bytes. [compress] false only in tests (so text can be searched).
Future<Uint8List> buildReportPdf(
  ReportPdfInput input, {
  required pw.Font regular,
  required pw.Font bold,
  bool compress = true,
}) async {
  final doc = pw.Document(
    compress: compress,
    title: '${input.type.title} · HisabBook',
    author: input.lender,
    creator: 'HisabBook',
  );
  final theme = pw.ThemeData.withFont(base: regular, bold: bold);
  final period = _period(input);

  doc.addPage(
    pw.MultiPage(
      theme: theme,
      pageFormat: PdfPageFormat.a4,
      orientation: input.type == ReportType.collection
          ? pw.PageOrientation.landscape
          : pw.PageOrientation.portrait,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 32),
      header: (context) => _header(input, period, context),
      footer: (context) => pw.Container(
        alignment: pw.Alignment.centerRight,
        margin: const pw.EdgeInsets.only(top: 8),
        child: pw.Text(
          'HisabBook · ${input.type.title} · page ${context.pageNumber} of ${context.pagesCount}',
          style: const pw.TextStyle(fontSize: 8, color: _muted),
        ),
      ),
      build: (context) => switch (input.type) {
        ReportType.expected => _expected(input.statement!),
        ReportType.collection => _collection(input.statement!),
        ReportType.lent => _lent(input.statement!),
        ReportType.overdue => _overdue(input.statement!),
        ReportType.par => _par(input.par!),
        ReportType.kamai => _kamai(input.kamai!),
      },
    ),
  );
  return doc.save();
}

String _period(ReportPdfInput input) {
  final s = input.statement;
  if (s != null && s.from != null && s.to != null) {
    return '${AppTheme.date(s.from!)} to ${AppTheme.date(s.to!)}';
  }
  final k = input.kamai;
  if (k != null) {
    return k.period == KamaiPeriod.month ? 'Year ${k.year}' : 'All years';
  }
  return 'As of ${AppTheme.date(input.generatedAt)}';
}

pw.Widget _header(ReportPdfInput input, String period, pw.Context context) {
  if (context.pageNumber > 1) {
    return pw.Padding(
      padding: const pw.EdgeInsets.only(bottom: 8),
      child: pw.Text(
        '${input.type.title} · $period',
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
                input.lender,
                style: const pw.TextStyle(fontSize: 10, color: _muted),
              ),
              pw.SizedBox(height: 2),
              pw.Text(
                input.type.title,
                style: pw.TextStyle(
                  fontSize: 18,
                  fontWeight: pw.FontWeight.bold,
                  color: _navy,
                ),
              ),
              pw.Text(period, style: const pw.TextStyle(fontSize: 10)),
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
pw.Widget _summary(List<(String, String)> items) => pw.Padding(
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
                  value,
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

/// A table: header row, data rows, an optional bold total row. [right] = columns aligned right.
pw.Widget _table(
  List<String> headers,
  List<List<String>> rows, {
  List<String>? total,
  Set<int> right = const {},
  Map<int, pw.TableColumnWidth>? widths,
}) {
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
    columnWidths: widths,
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(color: _line, width: 0.5),
    ),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _navy),
        repeat: true,
        children: [
          for (final (i, h) in headers.indexed) cell(h, i, head: true),
        ],
      ),
      if (rows.isEmpty)
        pw.TableRow(
          children: [
            for (var i = 0; i < headers.length; i++)
              cell(i == 0 ? 'Nothing in this time.' : '', i),
          ],
        ),
      for (final r in rows)
        pw.TableRow(children: [for (final (i, v) in r.indexed) cell(v, i)]),
      if (total != null)
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: _soft),
          children: [
            for (final (i, v) in total.indexed) cell(v, i, strong: true),
          ],
        ),
    ],
  );
}

String _who(Map<String, dynamic> r) => [
  r['borrower'] ?? '',
  if ((r['mobile'] ?? '') != '') r['mobile'],
].join('\n');

List<pw.Widget> _expected(ReportStatement s) {
  final t = s.totals;
  return [
    _summary([
      ('Kishte / byaj months', '${s.rows.length}'),
      ('Due', _money(t['due'])),
      ('Paid', _money(t['paid'])),
      ('Still to collect', _money(t['left'])),
    ]),
    _table(
      ['Due on', 'Borrower', 'Loan', 'Kisht', 'Due', 'Paid', 'Left'],
      [
        for (final r in s.rows)
          [
            _d(r['dueOn']),
            _who(r),
            '${r['loanNumber']}\n${_kind(r['kind'])}',
            r['kishtNo'] == null ? 'Byaj' : '${r['kishtNo']}',
            _money(r['due']),
            _money(r['paid']),
            _money(r['left']),
          ],
      ],
      total: [
        'Total',
        '',
        '',
        '',
        _money(t['due']),
        _money(t['paid']),
        _money(t['left']),
      ],
      right: {4, 5, 6},
    ),
  ];
}

List<pw.Widget> _collection(ReportStatement s) {
  final t = s.totals;
  final byMode = Map<String, dynamic>.from(t['byMode'] as Map? ?? const {});
  return [
    _summary([
      ('Payments', '${t['count'] ?? 0}'),
      ('Received', _money(t['amount'])),
      ('Principal back', _money(t['principal'])),
      ('Interest', _money(t['interest'])),
      (
        'Penalty + charges',
        _money(((t['penalty'] as num?) ?? 0) + ((t['charges'] as num?) ?? 0)),
      ),
    ]),
    if (byMode.isNotEmpty)
      pw.Padding(
        padding: const pw.EdgeInsets.only(bottom: 10),
        child: pw.Text(
          'By mode: ${byMode.entries.map((e) => '${_mode(e.key)} ${_money(e.value)}').join('  ·  ')}',
          style: const pw.TextStyle(fontSize: 9),
        ),
      ),
    _table(
      [
        'Date',
        'Borrower',
        'Loan',
        'Mode',
        'Received',
        'Principal',
        'Interest',
        'Penalty',
        'Charges',
        'Discount',
      ],
      [
        for (final r in s.rows)
          [
            _d(r['date']),
            _who(r),
            '${r['loanNumber']}',
            _mode(r['mode']),
            _money(r['amount']),
            _money(r['principal']),
            _money(r['interest']),
            _money(r['penalty']),
            _money(r['charges']),
            _money(r['discount']),
          ],
      ],
      total: [
        'Total',
        '',
        '',
        '',
        _money(t['amount']),
        _money(t['principal']),
        _money(t['interest']),
        _money(t['penalty']),
        _money(t['charges']),
        _money(t['discount']),
      ],
      right: {4, 5, 6, 7, 8, 9},
    ),
  ];
}

List<pw.Widget> _lent(ReportStatement s) {
  final t = s.totals;
  return [
    _summary([
      ('Loans given', '${t['count'] ?? 0}'),
      ('Loan amount', _money(t['principal'])),
      (
        'Kept at payout',
        _money(
          ((t['charges'] as num?) ?? 0) + ((t['upfrontInterest'] as num?) ?? 0),
        ),
      ),
      ('Handed over', _money(t['payout'])),
    ]),
    _table(
      [
        'Date',
        'Borrower',
        'Loan',
        'Type',
        'Amount',
        'Charges',
        'Upfront interest',
        'Handed over',
      ],
      [
        for (final r in s.rows)
          [
            _d(r['date']),
            _who(r),
            '${r['loanNumber']}',
            '${_kind(r['kind'])}${r['status'] == 'closed' ? '\n(closed)' : ''}',
            _money(r['principal']),
            _money(r['charges']),
            _money(r['upfrontInterest']),
            _money(r['payout']),
          ],
      ],
      total: [
        'Total',
        '',
        '',
        '',
        _money(t['principal']),
        _money(t['charges']),
        _money(t['upfrontInterest']),
        _money(t['payout']),
      ],
      right: {4, 5, 6, 7},
    ),
  ];
}

List<pw.Widget> _overdue(ReportStatement s) {
  final t = s.totals;
  return [
    _summary([
      ('Late loans', '${t['count'] ?? 0}'),
      ('Late amount', _money(t['overdue'])),
      ('Balance on these loans', _money(t['balance'])),
    ]),
    _table(
      [
        'Borrower',
        'Loan',
        'Late since',
        'Days late',
        'Kishte late',
        'Late amount',
        'Balance',
      ],
      [
        for (final r in s.rows)
          [
            _who(r),
            '${r['loanNumber']}\n${_kind(r['kind'])}',
            _d(r['lateSince']),
            '${r['days']}',
            '${r['lateCount']}',
            _money(r['overdue']),
            _money(r['balance']),
          ],
      ],
      total: [
        'Total',
        '',
        '',
        '',
        '',
        _money(t['overdue']),
        _money(t['balance']),
      ],
      right: {3, 4, 5, 6},
    ),
  ];
}

String _pct(double v) =>
    '${v == v.roundToDouble() ? v.toInt() : v.toStringAsFixed(1)}%';

List<pw.Widget> _par(ParReport p) => [
  _summary([
    ('Loan book (still owed)', inr(p.bookAmount)),
    ('Open loans', '${p.bookCount}'),
    for (final l in p.levels)
      ('PAR ${l.days}+', '${_pct(l.percent)} · ${inr(l.amount)}'),
  ]),
  pw.Text(
    'PAR N+ = balance of loans N or more days late ÷ loan book. The whole balance of a late loan counts.',
    style: const pw.TextStyle(fontSize: 8.5, color: _muted),
  ),
  pw.SizedBox(height: 10),
  pw.Text(
    'Late by days',
    style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
  ),
  pw.SizedBox(height: 4),
  _table(
    ['Days late', 'Loans', 'Late amount', 'Balance', '% of book'],
    [
      for (final b in p.buckets)
        [
          b.label,
          '${b.count}',
          inr(b.overdueAmount),
          inr(b.balance),
          _pct(b.percent),
        ],
    ],
    right: {1, 2, 3, 4},
  ),
  pw.SizedBox(height: 14),
  pw.Text(
    'Late loans',
    style: pw.TextStyle(fontSize: 12, fontWeight: pw.FontWeight.bold),
  ),
  pw.SizedBox(height: 4),
  _table(
    ['Borrower', 'Loan', 'Days late', 'Late amount', 'Balance'],
    [
      for (final i in p.items)
        [
          i.loan.borrowerName ?? '',
          i.loan.loanNumber ?? '',
          '${i.days}',
          inr(i.overdueAmount),
          inr(i.balance),
        ],
    ],
    right: {2, 3, 4},
  ),
];

List<pw.Widget> _kamai(KamaiReport k) {
  final t = k.total;
  return [
    _summary([
      ('Kamai', inr(t.total)),
      ('Interest / byaj', inr(t.interest)),
      ('Charges', inr(t.charges)),
      ('Penalty', inr(t.penalty)),
    ]),
    pw.Text(
      'Counted on the day the money came in. Principal coming back, discounts and waivers are not kamai.',
      style: const pw.TextStyle(fontSize: 8.5, color: _muted),
    ),
    pw.SizedBox(height: 10),
    _table(
      [
        k.period == KamaiPeriod.month ? 'Month' : 'Year',
        'Interest / byaj',
        'Charges',
        'Penalty',
        'Kamai',
        'Expected',
      ],
      [
        for (final b in k.bars)
          [
            b.key.length == 7 ? '${b.label} ${b.from.year}' : b.label,
            inr(b.interest),
            inr(b.charges),
            inr(b.penalty),
            inr(b.total),
            b.expected == null ? '' : '~${inr(b.expected!)}',
          ],
      ],
      total: [
        'Total',
        inr(t.interest),
        inr(t.charges),
        inr(t.penalty),
        inr(t.total),
        '',
      ],
      right: {1, 2, 3, 4, 5},
    ),
  ];
}
