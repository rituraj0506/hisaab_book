import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../core/theme/app_theme.dart';
import '../loans/data/models/loan_draft.dart';
import '../loans/data/models/loan_preview.dart';
import '../loans/presentation/widgets/loan_card.dart' show loanKindLabel, emiWord;
import '../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../payments/data/models/payment_models.dart';
import 'amount_words.dart';

/// What a loan was for and its vehicle / chassis number (owner, 11 Dec 2026), for
/// receipts and statements. A vehicle loan whose number has not come yet says
/// "Pending" — never a made-up number. Older loans have none of these lines.
List<(String, String)> loanAssetLines(LoanPreview loan) {
  final a = loan.asset;
  return [
    if (loan.purposeLabel != null) ('Loan for', loan.purposeLabel!),
    if ((a?.vehicleNumber ?? '').isNotEmpty)
      ('Vehicle no.', a!.vehicleNumber!)
    else if (loan.purpose?.vehicle ?? false)
      ('Vehicle no.', 'Pending'),
    if ((a?.chassisNumber ?? '').isNotEmpty) ('Chassis no.', a!.chassisNumber!),
  ];
}

/// Who issues the receipt (the lender, from the signed-in account).
class ReceiptLender {
  const ReceiptLender({required this.name, this.mobile});

  final String name;
  final String? mobile;
}

/// One payment's receipt (client requirement R5): who paid whom, how much, for what,
/// where it went and what is left after it.
class ReceiptData {
  const ReceiptData({
    required this.lender,
    required this.loan,
    required this.payment,
  });

  final ReceiptLender lender;
  final LoanPreview loan;
  final LedgerEntry payment;

  bool get cancelled => payment.reversed;

  /// "Kisht / EMI", "Penalty", "Loan settled".
  String get purposeLabel => switch (payment.purpose) {
    PaymentPurpose.penalty => 'Penalty',
    PaymentPurpose.settle => 'Loan settled (closed early)',
    PaymentPurpose.kisht =>
      loan.kind == LoanKind.byaj ? 'Byaj / loan' : emiWord(loan),
  };

  String get modeLabel => payment.mode?.label ?? 'Cash';

  /// What the loan was for and its vehicle / chassis number.
  List<(String, String)> get assetLines => loanAssetLines(loan);

  /// "7 Dec 2026, 5:42 PM" (date of the payment; time when it was saved, if known).
  String get when {
    final saved = payment.createdAt;
    final sameDay =
        saved != null &&
        saved.year == payment.date.year &&
        saved.month == payment.date.month &&
        saved.day == payment.date.day;
    return sameDay ? AppTheme.dateTime(saved) : AppTheme.date(payment.date);
  }

  /// Where the money went, as (label, amount), only parts that are not zero.
  List<(String, double)> get parts {
    final s = payment.split;
    if (s == null) return const [];
    final byaj = loan.kind == LoanKind.byaj;
    return [
      if (s.penalty > 0) ('Penalty', s.penalty),
      if (s.interest > 0) (byaj ? 'Byaj' : 'Interest', s.interest),
      if (s.principal > 0) ('Principal', s.principal),
      if (s.charges > 0) ('Charges', s.charges),
    ];
  }

  /// "Kisht 1: ₹1,100 · Kisht 2: ₹500" (empty for byaj loans).
  String get kishteLine {
    final k = payment.split?.kishte ?? const <KishtSplit>[];
    return k.map((x) => '${emiWord(loan)} ${x.no}: ${inr(x.total)}').join('  ·  ');
  }

  /// What was left after it, as (label, value).
  List<(String, String)> get balanceLines {
    final b = payment.balanceAfter;
    if (b == null) return const [];
    if (b.closed) return const [('Loan', 'Fully paid · closed')];
    final byaj = loan.kind == LoanKind.byaj;
    return [
      (
        byaj ? 'Loan left (byaj + principal)' : '${emiWord(loan, plural: true)} left',
        inr(b.kishteLeft + b.charges),
      ),
      if (b.penaltyLeft > 0) ('Penalty left', inr(b.penaltyLeft)),
      ('Total left', inr(b.total)),
      if (b.lateAmount > 0)
        (
          'Late',
          '${inr(b.lateAmount)}${b.lateCount > 0 ? ' (${b.lateCount} ${byaj ? (b.lateCount == 1 ? 'month' : 'months') : emiWord(loan, plural: b.lateCount != 1)})' : ''}',
        ),
      if (b.nextDueOn != null && b.nextDueAmount != null)
        (
          'Next due',
          '${inr(b.nextDueAmount!)} on ${AppTheme.date(b.nextDueOn!)}',
        ),
    ];
  }

  /// "akfinance_receipt_R-0001.pdf"
  String get fileName =>
      'akfinance_receipt_${payment.receiptNo ?? payment.id}.pdf';

  /// The receipt as a WhatsApp / SMS message.
  String toText() {
    final b = StringBuffer();
    if (cancelled) {
      b.writeln(
        '*CANCELLED* — this payment was undone${payment.reason == null ? '' : ' (${payment.reason})'}.\n',
      );
    }
    b.writeln(
      '*Payment receipt*${payment.receiptNo == null ? '' : ' ${payment.receiptNo}'}',
    );
    // A mobile number in every part, so whoever holds it can call (owner, 11 Dec 2026).
    b.writeln(
      '${lender.name}${lender.mobile == null ? '' : ' · Mobile: ${lender.mobile}'}',
    );
    b.writeln();
    b.writeln(
      'Received from: ${loan.borrowerName ?? '-'}${loan.borrowerMobile == null ? '' : ' (${loan.borrowerMobile})'}',
    );
    b.writeln('Loan: ${[?loan.loanNumber, loanKindLabel(loan)].join(' · ')}');
    for (final (label, value) in assetLines) {
      b.writeln('$label: $value');
    }
    b.writeln('Date: $when');
    b.writeln('*Amount: ${inr(payment.amount)}*');
    b.writeln(rupeesInWords(payment.amount));
    b.writeln('For: $purposeLabel · $modeLabel');
    for (final (label, value) in parts) {
      b.writeln('  $label: ${inr(value)}');
    }
    if ((payment.split?.discount ?? 0) > 0) {
      b.writeln('  Interest let go: ${inr(payment.split!.discount)}');
    }
    if (payment.note != null && payment.note!.trim().isNotEmpty) {
      b.writeln('Note: ${payment.note}');
    }
    final lines = balanceLines;
    if (lines.isNotEmpty) {
      b.writeln();
      b.writeln('After this payment:');
      for (final (label, value) in lines) {
        b.writeln('  $label: $value');
      }
    }
    b.writeln();
    b.write(
      'Thank you.${lender.mobile == null ? '' : ' Contact: ${lender.mobile}'}',
    );
    return b.toString();
  }
}

const _navy = PdfColor.fromInt(0xFF1E1B4B);
const _muted = PdfColor.fromInt(0xFF64748B);
const _soft = PdfColor.fromInt(0xFFF1F0FF);
const _line = PdfColor.fromInt(0xFFE2E8F0);
const _red = PdfColor.fromInt(0xFFB91C1C);
const _green = PdfColor.fromInt(0xFF047857);

/// The receipt as a one-page A5 PDF. [compress] false only in tests.
Future<Uint8List> buildReceiptPdf(
  ReceiptData r, {
  required pw.Font regular,
  required pw.Font bold,
  bool compress = true,
}) async {
  final doc = pw.Document(
    compress: compress,
    title: 'Receipt ${r.payment.receiptNo ?? ''}'.trim(),
    author: r.lender.name,
    creator: 'AK Finance',
  );
  pw.Widget row(
    String label,
    String value, {
    bool strong = false,
    PdfColor? color,
  }) => pw.Padding(
    padding: const pw.EdgeInsets.symmetric(vertical: 2.5),
    child: pw.Row(
      children: [
        pw.Expanded(
          child: pw.Text(
            label,
            style: const pw.TextStyle(fontSize: 9.5, color: _muted),
          ),
        ),
        pw.Text(
          value,
          style: pw.TextStyle(
            fontSize: strong ? 11 : 9.5,
            fontWeight: strong ? pw.FontWeight.bold : null,
            color: color,
          ),
        ),
      ],
    ),
  );
  pw.Widget section(String title, List<pw.Widget> children) => pw.Container(
    margin: const pw.EdgeInsets.only(top: 10),
    padding: const pw.EdgeInsets.fromLTRB(10, 8, 10, 8),
    decoration: pw.BoxDecoration(
      border: pw.Border.all(color: _line),
      borderRadius: pw.BorderRadius.circular(6),
    ),
    child: pw.Column(
      crossAxisAlignment: pw.CrossAxisAlignment.stretch,
      children: [
        pw.Text(
          title,
          style: pw.TextStyle(
            fontSize: 8.5,
            fontWeight: pw.FontWeight.bold,
            color: _navy,
            letterSpacing: 0.4,
          ),
        ),
        pw.SizedBox(height: 4),
        ...children,
      ],
    ),
  );
  final p = r.payment;
  doc.addPage(
    pw.Page(
      pageFormat: PdfPageFormat.a5,
      margin: const pw.EdgeInsets.all(24),
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
      build: (context) => pw.Column(
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        children: [
          if (r.cancelled)
            pw.Container(
              margin: const pw.EdgeInsets.only(bottom: 8),
              padding: const pw.EdgeInsets.all(6),
              color: _red,
              child: pw.Text(
                'CANCELLED — this payment was undone${p.reason == null ? '' : ': ${p.reason}'}',
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  color: PdfColors.white,
                  fontWeight: pw.FontWeight.bold,
                  fontSize: 10,
                ),
              ),
            ),
          pw.Row(
            crossAxisAlignment: pw.CrossAxisAlignment.start,
            children: [
              pw.Expanded(
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      r.lender.name,
                      style: pw.TextStyle(
                        fontSize: 14,
                        fontWeight: pw.FontWeight.bold,
                        color: _navy,
                      ),
                    ),
                    if (r.lender.mobile != null)
                      pw.Text(
                        'Mobile: ${r.lender.mobile}',
                        style: const pw.TextStyle(fontSize: 9, color: _muted),
                      ),
                  ],
                ),
              ),
              pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.end,
                children: [
                  pw.Text(
                    'PAYMENT RECEIPT',
                    style: pw.TextStyle(
                      fontSize: 11,
                      fontWeight: pw.FontWeight.bold,
                      color: _navy,
                    ),
                  ),
                  if (p.receiptNo != null)
                    pw.Text(
                      'No. ${p.receiptNo}',
                      style: pw.TextStyle(
                        fontSize: 10,
                        fontWeight: pw.FontWeight.bold,
                      ),
                    ),
                  pw.Text(
                    r.when,
                    style: const pw.TextStyle(fontSize: 9, color: _muted),
                  ),
                ],
              ),
            ],
          ),
          pw.Divider(color: _navy, thickness: 1.2),
          row(
            'Received from',
            '${r.loan.borrowerName ?? '-'}${r.loan.borrowerMobile == null ? '' : ' · ${r.loan.borrowerMobile}'}',
          ),
          row('Loan', [?r.loan.loanNumber, loanKindLabel(r.loan)].join(' · ')),
          for (final (label, value) in r.assetLines) row(label, value),
          row('For', r.purposeLabel),
          row('Paid by', r.modeLabel),
          if (p.note != null && p.note!.trim().isNotEmpty) row('Note', p.note!),
          pw.Container(
            margin: const pw.EdgeInsets.only(top: 10),
            padding: const pw.EdgeInsets.all(10),
            decoration: pw.BoxDecoration(
              color: _soft,
              borderRadius: pw.BorderRadius.circular(6),
            ),
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.start,
              children: [
                pw.Text(
                  'Amount received',
                  style: const pw.TextStyle(fontSize: 9, color: _muted),
                ),
                pw.Text(
                  inr(p.amount),
                  style: pw.TextStyle(
                    fontSize: 22,
                    fontWeight: pw.FontWeight.bold,
                    color: r.cancelled ? _red : _green,
                  ),
                ),
                pw.Text(
                  rupeesInWords(p.amount),
                  style: const pw.TextStyle(fontSize: 9.5),
                ),
              ],
            ),
          ),
          if (r.parts.isNotEmpty || (p.split?.discount ?? 0) > 0)
            section('WHERE IT WENT', [
              for (final (label, value) in r.parts) row(label, inr(value)),
              if ((p.split?.discount ?? 0) > 0)
                row('Interest let go (discount)', inr(p.split!.discount)),
              if (r.kishteLine.isNotEmpty)
                pw.Padding(
                  padding: const pw.EdgeInsets.only(top: 2),
                  child: pw.Text(
                    r.kishteLine,
                    style: const pw.TextStyle(fontSize: 8.5, color: _muted),
                  ),
                ),
            ]),
          if (r.balanceLines.isNotEmpty)
            section('AFTER THIS PAYMENT', [
              for (final (i, (label, value)) in r.balanceLines.indexed)
                row(
                  label,
                  value,
                  strong:
                      label == 'Total left' ||
                      i == 0 && r.payment.balanceAfter!.closed,
                ),
            ]),
          pw.Spacer(),
          pw.Divider(color: _line),
          pw.Text(
            'This is a computer-generated receipt.${r.lender.mobile == null ? '' : ' Questions? Call ${r.lender.name}: ${r.lender.mobile}'} · AK Finance',
            textAlign: pw.TextAlign.center,
            style: const pw.TextStyle(fontSize: 8, color: _muted),
          ),
        ],
      ),
    ),
  );
  return doc.save();
}
