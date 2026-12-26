import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../../../core/theme/app_theme.dart';
import '../../documents/amount_words.dart';
import '../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../payments/data/models/payment_models.dart' show PaymentPurpose;
import 'models/staff_models.dart';

/// The receipt an employee gives on the spot (EMPLOYEE_PANEL_TRACKER.md, D2 and D3).
/// Never interest, principal, the split or what is left: the employee's phone does
/// not have them.
extension CollectionReceipt on StaffCollection {
  /// Says what it is worth right now; a refused one must not pass as a receipt.
  String get statusLine => switch (status) {
    CollectionStatus.pending => 'Subject to confirmation by $lenderName',
    CollectionStatus.approved => 'Confirmed by $lenderName',
    CollectionStatus.rejected =>
      'REJECTED${reason == null ? '' : ': $reason'}. This receipt is not valid',
    CollectionStatus.cancelled => 'CANCELLED. This receipt is not valid',
    CollectionStatus.undone =>
      'UNDONE by $lenderName. This receipt is not valid',
  };

  bool get valid =>
      status == CollectionStatus.pending || status == CollectionStatus.approved;

  /// The day it was collected; with the time when it was saved the same day.
  String get when {
    final c = createdAt;
    final sameDay =
        c != null &&
        c.year == date.year &&
        c.month == date.month &&
        c.day == date.day;
    return sameDay ? AppTheme.dateTime(c) : AppTheme.date(date);
  }

  String get purposeLabel => purpose == PaymentPurpose.penalty
      ? 'Penalty'
      : loanKind == 'emi'
      ? 'EMI'
      : 'Loan payment';

  List<(String, String)> get lines => [
    ('Received from', '$borrowerName · $borrowerMobile'),
    ('Loan', loanNumber),
    ('Date', when),
    ('For', purposeLabel),
    ('Paid by', mode.label),
    if ((note ?? '').isNotEmpty) ('Note', note!),
    ('Collected by', employeeName),
  ];

  String get fileName => 'akfinance_collection_$receiptNo.pdf';

  /// As a WhatsApp / SMS message.
  String toText() => [
    '*Collection receipt* $receiptNo',
    [lenderName, if (lenderMobile != null) 'Mobile: $lenderMobile'].join(' · '),
    '',
    '*Amount: ${inr(amount)}*',
    rupeesInWords(amount),
    for (final (label, value) in lines) '$label: $value',
    '',
    valid ? statusLine : '*$statusLine*',
  ].join('\n');
}

/// One A5 page. [compress] false only in tests.
Future<Uint8List> buildCollectionReceiptPdf(
  StaffCollection c, {
  required pw.Font regular,
  required pw.Font bold,
  bool compress = true,
}) {
  const navy = PdfColor.fromInt(0xFF1E1B4B);
  const muted = PdfColor.fromInt(0xFF64748B);
  const red = PdfColor.fromInt(0xFFB91C1C);
  const green = PdfColor.fromInt(0xFF047857);
  final strong = pw.FontWeight.bold;
  final doc =
      pw.Document(
        compress: compress,
        title: 'Collection receipt ${c.receiptNo}',
        author: c.lenderName,
        creator: 'AK Finance',
      )..addPage(
        pw.Page(
          pageFormat: PdfPageFormat.a5,
          margin: const pw.EdgeInsets.all(24),
          theme: pw.ThemeData.withFont(base: regular, bold: bold),
          build: (_) => pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Text(
                c.lenderName,
                style: pw.TextStyle(
                  fontSize: 14,
                  fontWeight: strong,
                  color: navy,
                ),
              ),
              if (c.lenderMobile != null)
                pw.Text(
                  'Mobile: ${c.lenderMobile}',
                  style: const pw.TextStyle(fontSize: 9, color: muted),
                ),
              pw.SizedBox(height: 8),
              pw.Text(
                'COLLECTION RECEIPT  ${c.receiptNo}',
                style: pw.TextStyle(
                  fontSize: 11,
                  fontWeight: strong,
                  color: navy,
                ),
              ),
              pw.Divider(color: navy, thickness: 1.2),
              pw.Container(
                margin: const pw.EdgeInsets.symmetric(vertical: 8),
                padding: const pw.EdgeInsets.all(10),
                decoration: pw.BoxDecoration(
                  color: const PdfColor.fromInt(0xFFF1F0FF),
                  borderRadius: pw.BorderRadius.circular(6),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Text(
                      'Amount received',
                      style: const pw.TextStyle(fontSize: 9, color: muted),
                    ),
                    pw.Text(
                      inr(c.amount),
                      style: pw.TextStyle(
                        fontSize: 22,
                        fontWeight: strong,
                        color: c.valid ? green : red,
                      ),
                    ),
                    pw.Text(
                      rupeesInWords(c.amount),
                      style: const pw.TextStyle(fontSize: 9.5),
                    ),
                  ],
                ),
              ),
              for (final (label, value) in c.lines)
                pw.Padding(
                  padding: const pw.EdgeInsets.symmetric(vertical: 3),
                  child: pw.Row(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.SizedBox(
                        width: 90,
                        child: pw.Text(
                          label,
                          style: const pw.TextStyle(
                            fontSize: 9.5,
                            color: muted,
                          ),
                        ),
                      ),
                      pw.Expanded(
                        child: pw.Text(
                          value,
                          textAlign: pw.TextAlign.right,
                          style: const pw.TextStyle(fontSize: 9.5),
                        ),
                      ),
                    ],
                  ),
                ),
              pw.SizedBox(height: 10),
              pw.Text(
                c.statusLine,
                textAlign: pw.TextAlign.center,
                style: pw.TextStyle(
                  fontSize: 10,
                  fontWeight: strong,
                  color: c.valid ? navy : red,
                ),
              ),
              pw.Spacer(),
              pw.Text(
                'This is a computer-generated receipt. · AK Finance',
                textAlign: pw.TextAlign.center,
                style: const pw.TextStyle(fontSize: 8, color: muted),
              ),
            ],
          ),
        ),
      );
  return doc.save();
}
