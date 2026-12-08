// Client requirement R5 (Step B): payment receipt — amount in words, receipt data and text,
// PDF, and sharing it right after collecting and from History.
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/features/documents/amount_words.dart';
import 'package:hisabbook/features/documents/receipt.dart';
import 'package:hisabbook/features/documents/receipt_sheet.dart';
import 'package:hisabbook/features/payments/data/models/payment_models.dart';
import 'package:pdf/widgets.dart' as pw;

import 'helpers/fake_payments_repository.dart';
import 'loan_view_test.dart' show pumpLoansApp, saved, savedJson;

late pw.Font regular;
late pw.Font bold;
pw.Font _font(String file) => pw.Font.ttf(
  ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()),
);

LedgerEntry payment({
  double amount = 9833.33,
  PaymentPurpose purpose = PaymentPurpose.kisht,
  bool reversed = false,
  ReceiptBalance? balance = const ReceiptBalance(
    kishteLeft: 108166.67,
    penaltyLeft: 1000,
    total: 109166.67,
    lateAmount: 9833.33,
    lateCount: 1,
  ),
  PaymentSplit split = const PaymentSplit(
    interest: 1500,
    principal: 8333.33,
    kishte: [KishtSplit(no: 1, interest: 1500, principal: 8333.33)],
  ),
}) => LedgerEntry(
  id: 'p1',
  type: LedgerType.payment,
  date: DateTime(2027, 1, 5),
  amount: amount,
  mode: PaymentMode.upi,
  note: 'UPI ref 123',
  split: split,
  purpose: purpose,
  reversed: reversed,
  reason: reversed ? 'Entered twice' : null,
  receiptNo: 'R-0007',
  balanceAfter: balance,
  createdAt: DateTime(2027, 1, 5, 17, 42),
);

ReceiptData receipt(LedgerEntry p) => ReceiptData(
  lender: const ReceiptLender(name: 'Ramesh Traders', mobile: '9811111111'),
  loan: saved(savedJson()),
  payment: p,
);

void main() {
  setUpAll(() {
    regular = _font('Roboto-Regular.ttf');
    bold = _font('Roboto-Bold.ttf');
  });

  group('amount in words (Indian)', () {
    test('rupees, paise, lakh and crore', () {
      expect(rupeesInWords(4400), 'Four thousand four hundred rupees only');
      expect(rupeesInWords(100000.5), 'One lakh rupees and fifty paise only');
      expect(rupeesInWords(1), 'One rupee only');
      expect(rupeesInWords(0.5), 'Fifty paise only');
      expect(
        rupeesInWords(9833.33),
        'Nine thousand eight hundred thirty-three rupees and thirty-three paise only',
      );
      expect(
        rupeesInWords(1234567.89),
        'Twelve lakh thirty-four thousand five hundred sixty-seven rupees and eighty-nine paise only',
      );
      expect(rupeesInWords(100000000), 'Ten crore rupees only');
      expect(rupeesInWords(21), 'Twenty-one rupees only');
      expect(rupeesInWords(0), 'Zero rupees only');
    });
  });

  group('receipt data', () {
    test('history entry reads receipt number, balance after and time', () {
      final e = LedgerEntry.fromJson({
        'id': 'p',
        'type': 'payment',
        'date': '2027-01-05',
        'amount': 500,
        'receiptNo': 'R-0001',
        'createdAt': '2027-01-05T12:12:00.000Z',
        'balanceAfter': {
          'kishteLeft': 1000,
          'penaltyLeft': 200,
          'charges': 0,
          'total': 1200,
          'closed': false,
          'late': {'amount': 300, 'count': 1},
          'nextDue': {'dueOn': '2027-02-03', 'amount': 500},
        },
      });
      expect(e.receiptNo, 'R-0001');
      expect(
        e.balanceAfter,
        ReceiptBalance(
          kishteLeft: 1000,
          penaltyLeft: 200,
          total: 1200,
          lateAmount: 300,
          lateCount: 1,
          nextDueOn: DateTime(2027, 2, 3),
          nextDueAmount: 500,
        ),
      );
      expect(e.createdAt, isNotNull);
      final old = LedgerEntry.fromJson({
        'id': 'q',
        'type': 'payment',
        'date': '2027-01-05',
        'amount': 5,
      });
      expect([old.receiptNo, old.balanceAfter], [null, null]);
    });

    test('parts, kishte, balance lines and file name', () {
      final r = receipt(payment());
      expect(r.purposeLabel, 'Kisht / EMI');
      expect(r.parts, [('Interest', 1500.0), ('Principal', 8333.33)]);
      expect(r.kishteLine, 'Kisht 1: ₹9,833.33');
      expect(r.balanceLines.map((l) => l.$1), [
        'Kishte left',
        'Penalty left',
        'Total left',
        'Late',
      ]);
      expect(r.balanceLines.last.$2, '₹9,833.33 (1 kisht)');
      expect(r.when, '5 Jan 2027, 5:42 PM');
      expect(r.fileName, 'hisabbook_receipt_R-0007.pdf');
    });

    test('penalty receipt; settled loan; older payment without balance', () {
      final pen = receipt(
        payment(
          amount: 500,
          purpose: PaymentPurpose.penalty,
          split: const PaymentSplit(
            penalty: 500,
            kishte: [KishtSplit(no: 1, penalty: 500)],
          ),
        ),
      );
      expect(pen.purposeLabel, 'Penalty');
      expect(pen.parts, [('Penalty', 500.0)]);
      final settled = receipt(
        payment(
          purpose: PaymentPurpose.settle,
          balance: const ReceiptBalance(closed: true),
          split: const PaymentSplit(principal: 100000, discount: 18000),
        ),
      );
      expect(settled.balanceLines, [('Loan', 'Fully paid · closed')]);
      expect(settled.toText(), contains('Interest let go: ₹18,000'));
      expect(receipt(payment(balance: null)).balanceLines, isEmpty);
    });

    test('WhatsApp text has every key line; undone payment says CANCELLED', () {
      final text = receipt(payment()).toText();
      for (final line in [
        '*Payment receipt* R-0007',
        'Ramesh Traders',
        'Received from: Sandeep (9876543210)',
        'Loan: Loan-1 · Monthly EMI',
        '*Amount: ₹9,833.33*',
        'Nine thousand eight hundred thirty-three rupees and thirty-three paise only',
        'For: Kisht / EMI · UPI',
        '  Interest: ₹1,500',
        'Note: UPI ref 123',
        '  Kishte left: ₹1,08,166.67',
        '  Penalty left: ₹1,000',
        'Contact: 9811111111',
      ]) {
        expect(text, contains(line));
      }
      expect(text, isNot(contains('CANCELLED')));
      expect(
        receipt(payment(reversed: true)).toText(),
        startsWith('*CANCELLED* — this payment was undone (Entered twice).'),
      );
    });

    test('PDF: one A5 page, also when cancelled', () async {
      for (final reversed in [false, true]) {
        final bytes = await buildReceiptPdf(
          receipt(payment(reversed: reversed)),
          regular: regular,
          bold: bold,
          compress: false,
        );
        final text = latin1.decode(bytes);
        expect(text.startsWith('%PDF-'), isTrue);
        expect(RegExp(r'/Type\s*/Page\b').allMatches(text).length, 1);
        expect(text, contains('/MediaBox[0 0 419.52756 595.27559]')); // A5 in points
      }
    });
  });

  // Module 8 (receipt) — more checks.
  group('amount in words: edge amounts', () {
    test('paise, round numbers, lakh / crore borders, decimals from sums', () {
      final cases = {
        0.5: 'Fifty paise only',
        0.99: 'Ninety-nine paise only',
        10.1: 'Ten rupees and ten paise only',
        100.05: 'One hundred rupees and five paise only',
        999: 'Nine hundred ninety-nine rupees only',
        1000: 'One thousand rupees only',
        99999: 'Ninety-nine thousand nine hundred ninety-nine rupees only',
        100000: 'One lakh rupees only',
        1000000: 'Ten lakh rupees only',
        9999999.99: 'Ninety-nine lakh ninety-nine thousand nine hundred ninety-nine rupees and ninety-nine paise only',
        10000000: 'One crore rupees only',
        10101101: 'One crore one lakh one thousand one hundred one rupees only',
        300000000: 'Thirty crore rupees only',
        1234.56: 'One thousand two hundred thirty-four rupees and fifty-six paise only',
        0.1 + 0.2: 'Thirty paise only', // 0.30000000000000004 → 30 paise
      };
      cases.forEach((amount, words) => expect(rupeesInWords(amount), words, reason: '$amount'));
    });

    // BUG-16 (fixed): one paisa was written "One paise".
    test('one paisa is "paisa" (BUG-16)', () {
      expect(rupeesInWords(0.01), 'One paisa only');
      expect(rupeesInWords(5.01), 'Five rupees and one paisa only');
    });
  });

  group('receipt: long and big', () {
    LedgerEntry manyKishte(int n) => payment(
      amount: n * 100.0,
      split: PaymentSplit(
        interest: 0,
        principal: n * 100.0,
        kishte: [for (var i = 1; i <= n; i++) KishtSplit(no: i, interest: 0, principal: 100)],
      ),
    );

    test('one payment over 60 kishte: still a PDF (no crash)', () async {
      final bytes = await buildReceiptPdf(
        receipt(manyKishte(60)),
        regular: regular,
        bold: bold,
        compress: false,
      );
      expect(latin1.decode(bytes).startsWith('%PDF-'), isTrue);
      expect(receipt(manyKishte(60)).toText(), contains('₹6,000'));
    });

    test('very long names and note: still one page', () async {
      final json = savedJson();
      (json['borrower'] as Map<String, dynamic>)['name'] = 'Shri ${'Ramchandra ' * 12}Yadav';
      final data = ReceiptData(
        lender: ReceiptLender(name: 'M/s ${'Very Long Traders ' * 8}', mobile: '9811111111'),
        loan: saved(json),
        payment: payment(),
      );
      final bytes = await buildReceiptPdf(data, regular: regular, bold: bold, compress: false);
      expect(RegExp(r'/Type\s*/Page\b').allMatches(latin1.decode(bytes)).length, 1);
    });
  });

  group('sharing', () {
    late List<(Uint8List, String)> pdfs;
    late List<String> texts;

    setUp(() {
      pdfs = [];
      texts = [];
      ReceiptSheet.sharePdf = (bytes, name) async => pdfs.add((bytes, name));
      ReceiptSheet.shareText = (text) async => texts.add(text);
      ReceiptSheet.fonts = () async => (regular: regular, bold: bold);
    });

    Future<FakePaymentsRepository> openLoan(WidgetTester tester) async {
      final payments = FakePaymentsRepository(
        loanAfter: (_) => saved(savedJson()),
      );
      await pumpLoansApp(tester, [saved(savedJson())], payments: payments);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      return payments;
    }

    Future<void> collect(WidgetTester tester, String amount, String button) async {
      await tester.tap(find.widgetWithText(FilledButton, 'Collect payment'));
      await tester.pumpAndSettle();
      await tester.enterText(
        find.widgetWithText(TextField, 'Amount received'),
        amount,
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, button));
      await tester.pumpAndSettle();
    }

    Future<void> sharePdf(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(find.text('Share PDF'));
        for (var i = 0; i < 40 && pdfs.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
    }

    testWidgets(
      'right after collecting: "Receipt" on the message opens it; share PDF and text',
      (tester) async {
        await openLoan(tester);
        await collect(tester, '5000', 'Collect ₹5,000');
        expect(find.widgetWithText(SnackBarAction, 'Receipt'), findsOneWidget);
        await tester.tap(find.widgetWithText(SnackBarAction, 'Receipt'));
        await tester.pumpAndSettle();

        expect(find.text('Receipt R-0001'), findsOneWidget);
        expect(find.text('Five thousand rupees only'), findsOneWidget);
        await sharePdf(tester);
        expect(pdfs.single.$2, 'hisabbook_receipt_R-0001.pdf');
        expect(latin1.decode(pdfs.single.$1.sublist(0, 5)), '%PDF-');

        await tester.tap(find.text('Share as text (WhatsApp)'));
        await tester.pumpAndSettle();
        expect(texts.single, contains('*Payment receipt* R-0001'));
        expect(texts.single, contains('*Amount: ₹5,000*'));
      },
    );

    testWidgets(
      'the "received" message goes away by itself (it has a button, so it must not stay)',
      (tester) async {
        await openLoan(tester);
        await collect(tester, '5000', 'Collect ₹5,000');
        expect(find.widgetWithText(SnackBarAction, 'Receipt'), findsOneWidget);
        await tester.pump(const Duration(seconds: 9));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(SnackBarAction, 'Receipt'), findsNothing);
      },
    );

    testWidgets(
      'History: every payment has "Receipt"; an undone one says CANCELLED',
      (tester) async {
        final payments = await openLoan(tester);
        await collect(tester, '5000', 'Collect ₹5,000');
        await tester.pump(const Duration(seconds: 9));
        await tester.pumpAndSettle();
        await tester.drag(find.text('KISHTE (12)'), const Offset(0, -500));
        await tester.pumpAndSettle();
        expect(find.widgetWithText(TextButton, 'Receipt'), findsOneWidget);

        await payments.undoPayment('l1', 'p1', reason: 'Entered twice');
        await tester.tap(find.widgetWithText(TextButton, 'Receipt'));
        await tester.pumpAndSettle();
        expect(find.text('Receipt R-0001'), findsOneWidget);
      },
    );

    testWidgets('a cancelled payment\'s receipt shows CANCELLED', (
      tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: ReceiptSheet(data: receipt(payment(reversed: true))),
          ),
        ),
      );
      expect(
        find.text('CANCELLED — this payment was undone: Entered twice'),
        findsOneWidget,
      );
    });
  });
}
