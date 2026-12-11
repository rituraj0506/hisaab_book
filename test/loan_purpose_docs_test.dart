// Loan purpose + vehicle number on receipts, statements and reports (client requirement
// 11 Dec 2026, Step C). Owner: if the vehicle number never comes, every document must still
// show the purpose, mobile numbers, dates, amounts, interest and what is left — only the
// number reads "Pending".
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/features/documents/receipt.dart';
import 'package:hisabbook/features/documents/statement.dart';
import 'package:hisabbook/features/documents/statement_models.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/export/report_tables.dart';
import 'package:hisabbook/features/reports/export/xlsx_writer.dart';
import 'package:hisabbook/features/reports/pdf/report_pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import 'loan_purpose_test.dart' show rickshawJson;
import 'loan_view_test.dart' show savedJson;
import 'receipt_test.dart' show payment;
import 'report_excel_test.dart' show cells, rowOf;
import 'statement_test.dart' show partJson;

const lender = ReceiptLender(name: 'Ramesh Traders', mobile: '9811111111');

pw.Font _font(String file) => pw.Font.ttf(ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()));

ReceiptData receiptFor(Map<String, dynamic> loanJson) =>
    ReceiptData(lender: lender, loan: LoanPreview.fromJson(loanJson), payment: payment());

Statement statementFor(Map<String, dynamic> loanJson) =>
    Statement.forLoanJson({'asOf': '2027-01-05', ...partJson(loan: loanJson)});

void main() {
  late pw.Font regular;
  late pw.Font bold;
  setUpAll(() {
    regular = _font('Roboto-Regular.ttf');
    bold = _font('Roboto-Bold.ttf');
  });

  group('receipt', () {
    test('number never given: purpose + "Vehicle no.: Pending", and still everything else', () {
      final text = receiptFor(rickshawJson()).toText();
      for (final line in [
        'Ramesh Traders · Mobile: 9811111111', // lender + mobile at the top
        'Received from: Sandeep (9876543210)', // borrower + mobile
        'Loan for: E-rickshaw',
        'Vehicle no.: Pending',
        '*Amount: ₹9,833.33*', // amount
        'Nine thousand eight hundred thirty-three rupees and thirty-three paise only',
        'Date: ', // date
        '  Interest: ₹1,500', // interest part
        'After this payment:', // what is left
        'Contact: 9811111111', // mobile at the bottom
      ]) {
        expect(text, contains(line));
      }
      expect(text, isNot(contains('Chassis')));
    });

    test('with numbers: vehicle and chassis numbers on the receipt', () {
      final text = receiptFor({
        ...rickshawJson(vehicle: 'UP 32 AB 1234'),
        'asset': {'vehicleNumber': 'UP 32 AB 1234', 'chassisNumber': 'MBX123AB456', 'details': null},
      }).toText();
      expect(text, contains('Vehicle no.: UP 32 AB 1234'));
      expect(text, contains('Chassis no.: MBX123AB456'));
      expect(text, isNot(contains('Pending')));
    });

    test('older loan (no purpose) and a non-vehicle purpose: no vehicle line at all', () {
      final old = receiptFor(savedJson()).toText();
      expect(old, isNot(contains('Loan for')));
      expect(old, isNot(contains('Vehicle no.')));
      final battery = receiptFor({...savedJson(), 'purpose': 'battery'}).toText();
      expect(battery, contains('Loan for: Battery'));
      expect(battery, isNot(contains('Vehicle no.')));
    });

    test('PDF: one A5 page for pending, with numbers, and old loans', () async {
      for (final json in [rickshawJson(), rickshawJson(vehicle: 'UP 32 AB 1234'), savedJson()]) {
        final bytes = await buildReceiptPdf(receiptFor(json), regular: regular, bold: bold, compress: false);
        final pdf = latin1.decode(bytes);
        expect(pdf.startsWith('%PDF-'), isTrue);
        expect(RegExp(r'/Type\s*/Page\b').allMatches(pdf).length, 1);
      }
    });
  });

  group('statement', () {
    test('loan facts: purpose, "Vehicle no.: Pending", details; money lines still there', () {
      final facts = loanFacts(LoanPreview.fromJson({
        ...rickshawJson(),
        'asset': {'vehicleNumber': null, 'chassisNumber': null, 'details': 'Mahindra Treo'},
      }));
      final labels = [for (final (l, _) in facts) l];
      expect(labels.take(5), ['Loan', 'Loan for', 'Vehicle no.', 'Details', 'Given on']);
      expect(facts.firstWhere((f) => f.$1 == 'Vehicle no.').$2, 'Pending');
      expect(labels, containsAll(['Loan amount', 'Status']));
    });

    test('text has the lender mobile at the top; PDF builds for a pending loan', () async {
      final s = statementFor(rickshawJson());
      expect(statementText(s, lender), contains('Ramesh Traders · Mobile: 9811111111'));
      final bytes = await buildStatementPdf(s, lender, regular: regular, bold: bold, madeAt: DateTime(2027, 1, 5));
      expect(latin1.decode(bytes.sublist(0, 5)), '%PDF-');
    });
  });

  group('reports', () {
    test('"For" text: purpose + vehicle no., "No. pending", Other text, nothing for old loans', () {
      expect(forText({'purpose': 'e_rickshaw', 'vehicleNumber': 'UP 32 AB 1234'}), 'E-rickshaw · UP 32 AB 1234');
      expect(forText({'purpose': 'e_rickshaw', 'vehicleNumber': null}), 'E-rickshaw · No. pending');
      expect(forText({'purpose': 'battery'}), 'Battery');
      expect(forText({'purpose': 'other', 'purposeOther': 'Sewing machine'}), 'Sewing machine');
      expect(forText({}), '');
    });

    ReportPdfInput input(ReportType type, Map<String, dynamic> row) => ReportPdfInput(
      type: type,
      lender: 'Ramesh Traders',
      generatedAt: DateTime(2027, 1, 31),
      statement: ReportStatement.fromJson({
        'type': type.api,
        'asOf': '2027-01-31',
        'from': '2027-01-01',
        'to': '2027-01-31',
        'rows': [row],
        'totals': <String, dynamic>{},
        'customers': <dynamic>[],
      }),
    );

    test('every row-based report has a "For" column after "Loan"; PDF and Excel build', () async {
      final base = {
        'borrower': 'Sandeep', 'borrowerId': 'b1', 'mobile': '9876543210', 'loanNumber': 'Loan-1',
        'kind': 'emi', 'status': 'active', 'purpose': 'e_rickshaw', 'vehicleNumber': null,
        'date': '2027-01-10', 'dueOn': '2027-01-10', 'givenOn': '2027-01-01', 'kishtNo': 1,
        'amount': 100, 'due': 100, 'paid': 0, 'left': 100, 'total': 100, 'waived': 0,
        'principal': 100, 'interest': 0, 'penalty': 0, 'charges': 0, 'discount': 0, 'payout': 100,
        'upfrontInterest': 0, 'overdue': 100, 'balance': 100, 'days': 3, 'lateCount': 1, 'lateSince': '2027-01-28',
        'mode': 'cash',
      };
      for (final type in [ReportType.expected, ReportType.collection, ReportType.lent, ReportType.overdue, ReportType.interest, ReportType.penalty]) {
        final t = reportTables(input(type, base));
        final section = t.sections.single;
        final at = section.headers.indexOf('For');
        expect([type, at], [type, section.headers.indexOf('Loan') + 1]);
        expect([type, cellText(section.rows.first[at])], [type, 'E-rickshaw · No. pending']);
        // Total rows still line up with the headers.
        if (section.total != null) expect([type, section.total!.length], [type, section.headers.length]);
        final pdf = await buildReportPdf(input(type, base), regular: regular, bold: bold);
        expect(pdf.length, greaterThan(1000));
        final c = cells(buildReportXlsx(input(type, base)));
        final header = rowOf(c, section.headers.first);
        expect(c.values.any((v) => v.value == 'E-rickshaw · No. pending'), isTrue, reason: '$type');
        expect(header, greaterThan(0));
      }
    });
  });
}
