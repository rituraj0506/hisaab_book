import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/theme/app_theme.dart';
import '../loans/data/models/loan_draft.dart';
import '../loans/data/models/loan_preview.dart';
import '../loans/presentation/widgets/loan_card.dart' show loanKindLabel, emiWord;
import '../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../payments/data/models/payment_models.dart';
import 'receipt.dart' show ReceiptLender, loanAssetLines;
import 'statement_models.dart';

/// "akfinance_statement_Sandeep_2027-01-05.pdf"
String statementFileName(Statement s) {
  final name = s.borrowerName
      .replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_')
      .replaceAll(RegExp(r'^_|_$'), '');
  final d = s.asOf;
  String two(int n) => n.toString().padLeft(2, '0');
  final which = s.forBorrower ? 'statement' : 'loan_statement';
  return 'akfinance_${which}_${name.isEmpty ? 'borrower' : name}_${d.year}-${two(d.month)}-${two(d.day)}.pdf';
}

String _status(LoanPreview l) => switch (l.status) {
  LoanStatus.closed => 'Closed',
  LoanStatus.cancelled => 'Cancelled',
  LoanStatus.active =>
    l.onlyPenaltyLeft
        ? 'Open · only penalty left'
        : (l.isOverdue ? 'Open · late' : 'Open'),
};

String _kishtStatus(KishtStatus s) => switch (s) {
  KishtStatus.paid => 'Paid',
  KishtStatus.overdue => 'Late',
  KishtStatus.due => 'Due today',
  KishtStatus.upcoming => 'Upcoming',
  KishtStatus.cancelled => 'Cancelled',
};

String _purpose(LedgerEntry e) => switch (e.purpose) {
  PaymentPurpose.penalty => 'Penalty',
  PaymentPurpose.settle => 'Settlement',
  PaymentPurpose.kisht => 'EMI',
};

/// Key facts of one loan, as (label, value) lines.
List<(String, String)> loanFacts(LoanPreview l) => [
  ('Loan', [?l.loanNumber, loanKindLabel(l)].join(' · ')),
  ...loanAssetLines(l),
  if ((l.asset?.details ?? '').isNotEmpty) ('Details', l.asset!.details!),
  ('Given on', AppTheme.date(l.givenOn)),
  ('Loan amount', inr(l.principal)),
  if (l.kind != LoanKind.byaj && l.installmentCount > 0)
    (
      'EMIs',
      '${inr(l.installmentAmount)} × ${l.installmentCount} · ${l.paidCount} of ${l.installmentCount} paid',
    ),
  if (l.firstDueGraceText != null) ('Grace period', l.firstDueGraceText!),
  ('Status', _status(l)),
  if (l.overdueAmount > 0)
    (
      'Late',
      '${inr(l.overdueAmount)} · ${l.overdueCount} ${emiWord(l, plural: l.overdueCount != 1)} · ${l.daysOverdue} days',
    ),
  if (l.status == LoanStatus.active && l.nextDue != null)
    (
      'Next due',
      '${inr(l.nextDue!.amount)} on ${AppTheme.date(l.nextDue!.dueOn)}',
    ),
];

/// The statement as a WhatsApp / SMS message (short: totals per loan, no tables).
String statementText(Statement s, ReceiptLender lender) {
  final b = StringBuffer()
    ..writeln('*${s.forBorrower ? 'Account statement' : 'Loan statement'}*')
    ..writeln('${lender.name}${lender.mobile == null ? '' : ' · Mobile: ${lender.mobile}'}')
    ..writeln(
      '${s.borrowerName}${s.borrowerMobile == null ? '' : ' (${s.borrowerMobile})'} · as of ${AppTheme.date(s.asOf)}',
    );
  if (s.forBorrower && s.parts.length > 1) {
    b
      ..writeln()
      ..writeln('All loans: ${s.parts.length} (${s.openLoans} open)')
      ..writeln('Paid so far: ${inr(s.received)}')
      ..writeln('*Total left: ${inr(s.totalLeft)}*');
  }
  for (final p in s.parts) {
    final l = p.loan;
    b
      ..writeln()
      ..writeln(
        '*${[?l.loanNumber, loanKindLabel(l)].join(' · ')}* — ${_status(l)}',
      )
      ..writeln('Loan ${inr(l.principal)} on ${AppTheme.date(l.givenOn)}');
    if (l.kind != LoanKind.byaj && l.installmentCount > 0) {
      b.writeln(
        '${emiWord(l, plural: true)} paid: ${l.paidCount} of ${l.installmentCount} (${inr(l.installmentAmount)} each)',
      );
    }
    b
      ..writeln('Paid so far: ${inr(p.received.amount)}')
      ..writeln(
        'Interest: ${inr(l.interestSummary.total)} · paid ${inr(l.interestSummary.paid)} · left ${inr(l.interestSummary.left)}',
      );
    if (l.penaltyTotal > 0) {
      b.writeln(
        'Penalty: ${inr(l.penaltyTotal)} · paid ${inr(l.penaltyPaid)} · left ${inr(l.penaltyLeft)}',
      );
    }
    if (l.status == LoanStatus.active) {
      b.writeln(
        '*Left: ${inr(l.totalOutstanding)}*${l.penaltyLeft > 0 ? ' (EMIs ${inr(l.kishteLeft + l.pendingCharges)} + penalty ${inr(l.penaltyLeft)})' : ''}',
      );
      if (l.overdueAmount > 0) {
        b.writeln('Late: ${inr(l.overdueAmount)} (${l.daysOverdue} days)');
      }
      if (l.nextDue != null) {
        b.writeln(
          'Next due: ${inr(l.nextDue!.amount)} on ${AppTheme.date(l.nextDue!.dueOn)}',
        );
      }
    }
  }
  b
    ..writeln()
    ..write(
      '${lender.name}${lender.mobile == null ? '' : ' · ${lender.mobile}'}',
    );
  return b.toString();
}

const _navy = PdfColor.fromInt(0xFF1E1B4B);
const _muted = PdfColor.fromInt(0xFF64748B);
const _line = PdfColor.fromInt(0xFFE2E8F0);
const _soft = PdfColor.fromInt(0xFFF1F0FF);
const _red = PdfColor.fromInt(0xFFB91C1C);

/// The statement as an A4 PDF. [compress] false only in tests.
Future<Uint8List> buildStatementPdf(
  Statement s,
  ReceiptLender lender, {
  required pw.Font regular,
  required pw.Font bold,
  required DateTime madeAt,
  bool compress = true,
}) async {
  final title = s.forBorrower ? 'Account statement' : 'Loan statement';
  final doc = pw.Document(
    compress: compress,
    title: '$title · ${s.borrowerName}',
    author: lender.name,
    creator: 'AK Finance',
  );

  pw.Widget cell(
    String text, {
    bool head = false,
    bool strong = false,
    bool right = false,
    PdfColor? color,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(horizontal: 4, vertical: 3.5),
    child: pw.Text(
      text,
      textAlign: right ? pw.TextAlign.right : pw.TextAlign.left,
      style: pw.TextStyle(
        fontSize: head ? 7.5 : 8.5,
        fontWeight: head || strong ? pw.FontWeight.bold : null,
        color: head ? PdfColors.white : color,
      ),
    ),
  );

  pw.Widget table(
    List<String> headers,
    List<List<String>> rows, {
    Set<int> right = const {},
    Set<int> strongRows = const {},
    Set<int> mutedRows = const {},
  }) => pw.Table(
    border: const pw.TableBorder(
      horizontalInside: pw.BorderSide(color: _line, width: 0.5),
    ),
    children: [
      pw.TableRow(
        decoration: const pw.BoxDecoration(color: _navy),
        repeat: true,
        children: [
          for (final (i, h) in headers.indexed)
            cell(h, head: true, right: right.contains(i)),
        ],
      ),
      for (final (r, row) in rows.indexed)
        pw.TableRow(
          decoration: strongRows.contains(r)
              ? const pw.BoxDecoration(color: _soft)
              : null,
          children: [
            for (final (i, v) in row.indexed)
              cell(
                v,
                right: right.contains(i),
                strong: strongRows.contains(r),
                color: mutedRows.contains(r) ? _muted : null,
              ),
          ],
        ),
    ],
  );

  pw.Widget heading(String text) => pw.Padding(
    padding: const pw.EdgeInsets.only(top: 10, bottom: 4),
    child: pw.Text(
      text,
      style: pw.TextStyle(
        fontSize: 10.5,
        fontWeight: pw.FontWeight.bold,
        color: _navy,
      ),
    ),
  );

  List<pw.Widget> loanSection(LoanStatementPart p) {
    final l = p.loan;
    final money = <List<String>>[
      [
        'Principal',
        inr(l.principal),
        inr(l.principalPaid),
        '—',
        inr(l.principalOutstanding),
      ],
      [
        'Interest',
        inr(l.interestSummary.total),
        inr(l.interestSummary.paid),
        inr(l.interestSummary.waived),
        inr(l.interestSummary.left),
      ],
      if (l.penaltyTotal > 0 || l.penaltyWaived > 0)
        [
          'Penalty (separate)',
          inr(l.penaltyTotal),
          inr(l.penaltyPaid),
          inr(l.penaltyWaived),
          inr(l.penaltyLeft),
        ],
      if (l.chargesTotal > 0)
        [
          'Charges',
          inr(l.chargesTotal),
          inr(l.chargesTotal - l.pendingCharges),
          '—',
          inr(l.pendingCharges),
        ],
      ['Total', '', inr(p.received.amount), '', inr(l.totalOutstanding)],
    ];
    return [
      pw.Container(
        margin: const pw.EdgeInsets.only(top: 14),
        padding: const pw.EdgeInsets.fromLTRB(8, 6, 8, 6),
        color: _soft,
        child: pw.Text(
          '${[?l.loanNumber, loanKindLabel(l)].join(' · ')} — ${_status(l)}',
          style: pw.TextStyle(
            fontSize: 11.5,
            fontWeight: pw.FontWeight.bold,
            color: _navy,
          ),
        ),
      ),
      pw.SizedBox(height: 4),
      for (final (label, value) in loanFacts(l))
        pw.Row(
          children: [
            pw.SizedBox(
              width: 90,
              child: pw.Text(
                label,
                style: const pw.TextStyle(fontSize: 8.5, color: _muted),
              ),
            ),
            pw.Expanded(
              child: pw.Text(
                value,
                style: pw.TextStyle(
                  fontSize: 8.5,
                  color: label == 'Late' ? _red : null,
                ),
              ),
            ),
          ],
        ),
      heading('Money'),
      table(
        ['', 'Total', 'Paid', 'Waived', 'Left'],
        money,
        right: {1, 2, 3, 4},
        strongRows: {money.length - 1},
      ),
      if (l.installments.isNotEmpty) ...[
        heading('EMIs'),
        table(
          ['No', 'Due on', 'Amount', 'Paid', 'Left', 'Penalty left', 'Status'],
          [
            for (final k in l.installments)
              [
                '${k.no}',
                AppTheme.date(k.dueOn),
                inr(k.total),
                inr(k.paid),
                inr(k.due),
                k.penaltyLeft > 0 ? inr(k.penaltyLeft) : '',
                _kishtStatus(k.status),
              ],
          ],
          right: {2, 3, 4, 5},
        ),
      ],
      heading('Payments'),
      if (p.payments.isEmpty)
        pw.Text(
          'No payment yet.',
          style: const pw.TextStyle(fontSize: 8.5, color: _muted),
        )
      else
        table(
          [
            'Date',
            'Receipt',
            'For',
            'Mode',
            'Amount',
            'Interest',
            'Principal',
            'Penalty',
          ],
          [
            for (final e in p.payments)
              [
                AppTheme.date(e.date),
                e.receiptNo ?? '',
                e.reversed ? '${_purpose(e)} (undone)' : _purpose(e),
                e.mode?.label ?? '',
                inr(e.amount),
                inr(e.split?.interest ?? 0),
                inr(e.split?.principal ?? 0),
                inr(e.split?.penalty ?? 0),
              ],
          ],
          right: {4, 5, 6, 7},
          mutedRows: {
            for (final (i, e) in p.payments.indexed)
              if (e.reversed) i,
          },
        ),
    ];
  }

  doc.addPage(
    pw.MultiPage(
      pageFormat: PdfPageFormat.a4,
      margin: const pw.EdgeInsets.fromLTRB(28, 28, 28, 30),
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      header: (context) => context.pageNumber == 1
          ? pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 8),
              padding: const pw.EdgeInsets.only(bottom: 8),
              decoration: const pw.BoxDecoration(
                border: pw.Border(
                  bottom: pw.BorderSide(color: _navy, width: 1.5),
                ),
              ),
              child: pw.Row(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Expanded(
                    child: pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          lender.name,
                          style: pw.TextStyle(
                            fontSize: 14,
                            fontWeight: pw.FontWeight.bold,
                            color: _navy,
                          ),
                        ),
                        if (lender.mobile != null)
                          pw.Text(
                            'Mobile: ${lender.mobile}',
                            style: const pw.TextStyle(
                              fontSize: 9,
                              color: _muted,
                            ),
                          ),
                      ],
                    ),
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.end,
                    children: [
                      pw.Text(
                        title.toUpperCase(),
                        style: pw.TextStyle(
                          fontSize: 11,
                          fontWeight: pw.FontWeight.bold,
                          color: _navy,
                        ),
                      ),
                      pw.Text(
                        'As of ${AppTheme.date(s.asOf)}',
                        style: const pw.TextStyle(fontSize: 9),
                      ),
                      pw.Text(
                        'Made on ${AppTheme.dateTime(madeAt)}',
                        style: const pw.TextStyle(fontSize: 8, color: _muted),
                      ),
                    ],
                  ),
                ],
              ),
            )
          : pw.Padding(
              padding: const pw.EdgeInsets.only(bottom: 6),
              child: pw.Text(
                '$title · ${s.borrowerName}',
                style: const pw.TextStyle(fontSize: 8.5, color: _muted),
              ),
            ),
      footer: (context) => pw.Row(
        children: [
          pw.Expanded(
            child: pw.Text(
              'This is a computer-generated statement. · AK Finance',
              style: const pw.TextStyle(fontSize: 7.5, color: _muted),
            ),
          ),
          pw.Text(
            'Page ${context.pageNumber} of ${context.pagesCount}',
            style: const pw.TextStyle(fontSize: 7.5, color: _muted),
          ),
        ],
      ),
      build: (context) => [
        pw.Text(
          '${s.borrowerName}${s.borrowerMobile == null ? '' : ' · ${s.borrowerMobile}'}',
          style: pw.TextStyle(fontSize: 13, fontWeight: pw.FontWeight.bold),
        ),
        if (s.forBorrower)
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 8),
            child: pw.Row(
              children: [
                for (final (i, (label, value)) in [
                  ('Loans', '${s.parts.length} (${s.openLoans} open)'),
                  ('Loan amount', inr(s.loanAmount)),
                  ('Paid so far', inr(s.received)),
                  ('Total left', inr(s.totalLeft)),
                  if (s.penaltyLeft > 0) ('Penalty left', inr(s.penaltyLeft)),
                ].indexed) ...[
                  if (i > 0) pw.SizedBox(width: 6),
                  pw.Expanded(
                    child: pw.Container(
                      padding: const pw.EdgeInsets.all(6),
                      decoration: pw.BoxDecoration(
                        color: _soft,
                        borderRadius: pw.BorderRadius.circular(5),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            label,
                            style: const pw.TextStyle(
                              fontSize: 7.5,
                              color: _muted,
                            ),
                          ),
                          pw.Text(
                            value,
                            style: pw.TextStyle(
                              fontSize: 10.5,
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
          ),
        if (s.parts.isEmpty)
          pw.Padding(
            padding: const pw.EdgeInsets.only(top: 14),
            child: pw.Text(
              'No loans.',
              style: const pw.TextStyle(color: _muted),
            ),
          ),
        for (final p in s.parts) ...loanSection(p),
      ],
    ),
  );
  return doc.save();
}
