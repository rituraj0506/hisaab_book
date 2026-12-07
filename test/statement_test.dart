// Client requirement R4 (Step C): loan and borrower statements — models, HTTP, text, PDF,
// and the share sheet (from the loan menu and for a borrower).
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/documents/receipt.dart';
import 'package:hisabbook/features/documents/receipt_sheet.dart';
import 'package:hisabbook/features/documents/statement.dart';
import 'package:hisabbook/features/documents/statement_models.dart';
import 'package:hisabbook/features/documents/statement_sheet.dart';
import 'package:hisabbook/features/payments/data/payments_repository_impl.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';
import 'package:pdf/widgets.dart' as pw;

import 'helpers/fake_adapter.dart';
import 'helpers/fake_payments_repository.dart';
import 'loan_view_test.dart' show pumpLoansApp, saved, savedJson;
import 'penalty_apart_test.dart' show withPenaltyJson;

late pw.Font regular;
late pw.Font bold;
pw.Font _font(String file) => pw.Font.ttf(
  ByteData.sublistView(File('assets/fonts/$file').readAsBytesSync()),
);

const lender = ReceiptLender(name: 'Ramesh Traders', mobile: '9811111111');

Map<String, dynamic> paymentJson(
  int i, {
  bool reversed = false,
  String purpose = 'kisht',
}) => {
  'id': 'p$i',
  'type': 'payment',
  'date': '2027-01-0${(i % 9) + 1}',
  'amount': 1000 + i,
  'mode': 'cash',
  'purpose': purpose,
  'receiptNo': 'R-${i.toString().padLeft(4, '0')}',
  'reversed': reversed,
  'allocation': {'interest': 100, 'principal': 900 + i, 'penalty': 0},
};

Map<String, dynamic> partJson({
  Map<String, dynamic>? loan,
  int payments = 2,
}) => {
  'loan': {
    ...(loan ?? withPenaltyJson(penaltyLeft: 1500)),
    'principalPaid': 1800,
    'interestSummary': {
      'total': 18000,
      'paid': 1500,
      'waived': 0,
      'left': 16500,
    },
  },
  'transactions': [
    {'id': 'd', 'type': 'disbursal', 'date': '2026-12-03', 'amount': 100000},
    for (var i = 1; i <= payments; i++)
      paymentJson(i, reversed: i == payments && payments > 1),
  ],
  'received': {
    'count': payments - 1,
    'amount': 1001,
    'interest': 100,
    'principal': 901,
    'penalty': 0,
    'charges': 0,
    'discount': 0,
  },
};

Statement loanStatement({int payments = 2}) => Statement.forLoanJson({
  'asOf': '2027-01-05',
  ...partJson(payments: payments),
});

Statement borrowerStatement() => Statement.forBorrowerJson({
  'asOf': '2027-01-05',
  'scope': 'all',
  'borrower': {'id': 'b1', 'name': 'Sandeep Kumar', 'mobile': '9876543210'},
  'loans': [
    partJson(
      loan: savedJson(status: 'closed')..['totalOutstanding'] = 0,
      payments: 1,
    ),
    partJson(),
  ],
  'totals': {},
});

void main() {
  setUpAll(() {
    regular = _font('Roboto-Regular.ttf');
    bold = _font('Roboto-Bold.ttf');
  });

  group('models', () {
    test('a loan statement: loan with interest summary, ledger, received', () {
      final s = loanStatement();
      expect(s.forBorrower, isFalse);
      expect(s.borrowerName, 'Sandeep');
      final p = s.parts.single;
      expect(p.loan.interestSummary.left, 16500);
      expect(p.loan.principalPaid, 1800);
      expect(p.payments, hasLength(2));
      expect(p.payments.last.reversed, isTrue);
      expect(p.received.amount, 1001);
      expect(
        [s.totalLeft, s.penaltyLeft, s.interestLeft],
        [119500, 1500, 16500],
      );
    });

    test('a borrower statement adds up all loans', () {
      final s = borrowerStatement();
      expect(s.forBorrower, isTrue);
      expect(s.parts, hasLength(2));
      expect(s.openLoans, 1);
      expect(s.received, 2002);
      expect(s.totalLeft, 119500);
      expect(s.loanAmount, 200000);
    });
  });

  test('HTTP: loan and borrower statement paths', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter(
      (o) => o.path.startsWith('/loans/')
          ? (
              200,
              {
                'success': true,
                'data': {
                  'statement': {'asOf': '2027-01-05', ...partJson()},
                },
              },
            )
          : (
              200,
              {
                'success': true,
                'data': {
                  'statement': {
                    'asOf': '2027-01-05',
                    'borrower': {'name': 'X'},
                    'loans': [],
                    'totals': {},
                  },
                },
              },
            ),
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = PaymentsRepositoryImpl(
      DioClient(storage: SecureStorage(), dio: dio),
    );
    expect((await repo.loanStatement('l1')).parts, hasLength(1));
    expect(adapter.requests.last.path, '/loans/l1/statement');
    expect((await repo.borrowerStatement('b1', openOnly: true)).parts, isEmpty);
    expect(adapter.requests.last.path, '/borrowers/b1/statement');
    expect(adapter.requests.last.queryParameters, {'scope': 'open'});
  });

  group('text, file name, PDF', () {
    test(
      'WhatsApp text: totals per loan, interest and penalty on their own lines',
      () {
        final t = statementText(loanStatement(), lender);
        for (final line in [
          '*Loan statement*',
          'Ramesh Traders',
          'Sandeep (9876543210) · as of 5 Jan 2027',
          '*Loan-1 · Monthly EMI* — Open · late',
          'Kishte paid: 0 of 12 (₹9,833.33 each)',
          'Paid so far: ₹1,001',
          'Interest: ₹18,000 · paid ₹1,500 · left ₹16,500',
          'Penalty: ₹2,000 · paid ₹500 · left ₹1,500',
          '*Left: ₹1,19,500* (kishte ₹1,18,000 + penalty ₹1,500)',
          'Ramesh Traders · 9811111111',
        ]) {
          expect(t, contains(line));
        }
        final b = statementText(borrowerStatement(), lender);
        expect(b, contains('*Account statement*'));
        expect(b, contains('All loans: 2 (1 open)'));
        expect(b, contains('*Total left: ₹1,19,500*'));
        expect(b, contains('— Closed'));
      },
    );

    test('file names', () {
      expect(
        statementFileName(loanStatement()),
        'hisabbook_loan_statement_Sandeep_2027-01-05.pdf',
      );
      expect(
        statementFileName(borrowerStatement()),
        'hisabbook_statement_Sandeep_Kumar_2027-01-05.pdf',
      );
    });

    test('loan facts', () {
      final f = loanFacts(loanStatement().parts.single.loan)
          .map((e) => e.$1)
          .toList();
      expect(
        f,
        containsAll([
          'Loan',
          'Given on',
          'Loan amount',
          'Kishte',
          'Status',
          'Late',
        ]),
      );
    });

    Future<int> pages(Statement s) async {
      final bytes = await buildStatementPdf(
        s,
        lender,
        regular: regular,
        bold: bold,
        madeAt: DateTime(2027, 1, 5, 18),
        compress: false,
      );
      final text = latin1.decode(bytes);
      expect(text.startsWith('%PDF-'), isTrue);
      return RegExp(r'/Type\s*/Page\b').allMatches(text).length;
    }

    test('PDF: a loan, a borrower with two loans, a long history over pages, no loans', () async {
      expect(await pages(loanStatement()), greaterThanOrEqualTo(1));
      expect(await pages(borrowerStatement()), greaterThanOrEqualTo(1));
      expect(await pages(loanStatement(payments: 80)), greaterThan(2));
      final none = Statement(
        asOf: DateTime(2027, 1, 5),
        borrowerName: 'X',
        parts: const [],
        forBorrower: true,
      );
      expect(await pages(none), 1);
    });
  });

  group('share sheet', () {
    late List<(Uint8List, String)> pdfs;
    late List<String> texts;

    setUp(() {
      pdfs = [];
      texts = [];
      ReceiptSheet.sharePdf = (bytes, name) async => pdfs.add((bytes, name));
      ReceiptSheet.shareText = (text) async => texts.add(text);
      ReceiptSheet.fonts = () async => (regular: regular, bold: bold);
    });

    Future<void> sharePdf(WidgetTester tester) async {
      await tester.runAsync(() async {
        await tester.tap(find.text('Share PDF'));
        for (var i = 0; i < 60 && pdfs.isEmpty; i++) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await tester.pump();
        }
      });
      await tester.pumpAndSettle();
    }

    testWidgets('loan page ⋮ → Share statement: summary, PDF and text', (
      tester,
    ) async {
      final payments = FakePaymentsRepository(
        loanAfter: (_) => saved(withPenaltyJson()),
      );
      await pumpLoansApp(tester, [
        saved(withPenaltyJson()),
      ], payments: payments);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Share statement'));
      await tester.pumpAndSettle();

      expect(payments.statementCalls.single, 'loan:l1');
      expect(find.text('Loan statement'), findsOneWidget);
      expect(find.text('Penalty left'), findsOneWidget);
      expect(find.text('Total left'), findsOneWidget);

      await sharePdf(tester);
      expect(pdfs.single.$2, 'hisabbook_loan_statement_Sandeep_2027-01-05.pdf');
      await tester.tap(find.text('Share as text (WhatsApp)'));
      await tester.pumpAndSettle();
      expect(texts.single, startsWith('*Loan statement*'));
    });

    testWidgets('a closed loan: the menu has only Share statement', (
      tester,
    ) async {
      final closed = saved(
        savedJson(status: 'closed')..['totalOutstanding'] = 0,
      );
      await pumpLoansApp(tester, [
        closed,
      ], payments: FakePaymentsRepository(loanAfter: (_) => closed));
      await tester.tap(find.text('Closed'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Share statement'), findsOneWidget);
      expect(find.text('Settle loan early'), findsNothing);
      expect(find.text('Cancel loan'), findsNothing);
    });

    Future<FakePaymentsRepository> pumpBorrowerSheet(
      WidgetTester tester,
    ) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final payments = FakePaymentsRepository(
        loanAfter: (_) => saved(withPenaltyJson()),
      );
      await tester.pumpWidget(
        RepositoryProvider<PaymentsRepository>.value(
          value: payments,
          child: MaterialApp(
            theme: AppTheme.light,
            home: Builder(
              builder: (context) => Scaffold(
                body: Center(
                  child: TextButton(
                    onPressed: () => StatementSheet.forBorrower(context, 'b1'),
                    child: const Text('open'),
                  ),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      return payments;
    }

    testWidgets('borrower statement: all loans, then "Open only" asks again', (
      tester,
    ) async {
      final payments = await pumpBorrowerSheet(tester);
      expect(find.text('Account statement'), findsOneWidget);
      expect(payments.statementCalls.single, 'borrower:b1:all');
      await tester.tap(find.text('Open only'));
      await tester.pumpAndSettle();
      expect(payments.statementCalls.last, 'borrower:b1:open');
      await tester.tap(find.text('Share as text (WhatsApp)'));
      await tester.pumpAndSettle();
      expect(texts.single, startsWith('*Account statement*'));
    });

    testWidgets('could not load: message and Try again', (tester) async {
      tester.view.physicalSize = const Size(1080, 2400);
      tester.view.devicePixelRatio = 2.75;
      addTearDown(tester.view.reset);
      final payments = FakePaymentsRepository(
        loanAfter: (_) => saved(withPenaltyJson()),
      )..failStatementWith = ApiException('Server is down', statusCode: 500);
      await tester.pumpWidget(
        RepositoryProvider<PaymentsRepository>.value(
          value: payments,
          child: MaterialApp(
            home: Builder(
              builder: (context) => Scaffold(
                body: TextButton(
                  onPressed: () => StatementSheet.forLoan(context, 'l1'),
                  child: const Text('open'),
                ),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(find.text('Server is down'), findsOneWidget);
      expect(
        tester
            .widget<FilledButton>(
              find.widgetWithText(FilledButton, 'Share PDF'),
            )
            .onPressed,
        isNull,
      );
      payments.failStatementWith = null;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Total left'), findsOneWidget);
    });
  });
}
