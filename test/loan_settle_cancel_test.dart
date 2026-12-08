// Step 6 (Flutter) — settle early with a discount, cancel a wrong loan.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/loans/presentation/widgets/loan_card.dart';
import 'package:hisabbook/features/payments/data/models/payment_models.dart';
import 'package:hisabbook/features/payments/data/payments_repository_impl.dart';

import 'helpers/fake_adapter.dart';
import 'helpers/fake_payments_repository.dart';
import 'loan_view_test.dart' show pumpLoansApp, saved, savedJson;

LoanPreview activeLoan() => saved(savedJson());
LoanPreview closedLoan() => saved(savedJson(status: 'closed')..['totalOutstanding'] = 0);
LoanPreview cancelledLoan(String reason) => saved(
  savedJson(status: 'cancelled', nextDue: null)
    ..['totalOutstanding'] = 0
    ..['cancelReason'] = reason,
);

void main() {
  test('models: quote, cancelled status, discount, cancelled ledger entry', () {
    final q = SettlementQuote.fromJson({
      'date': '2027-01-05', 'charges': 0, 'penalty': 1000, 'interest': 18000,
      'principal': 100000, 'total': 119000, 'maxDiscount': 18000,
    });
    expect([q.total, q.maxDiscount, q.penalty], [119000, 18000, 1000]);

    final c = cancelledLoan('Wrong borrower');
    expect(c.status, LoanStatus.cancelled);
    expect(LoanStanding.of(c).text, 'Cancelled · Wrong borrower');
    expect(KishtStatus.fromJson('cancelled'), KishtStatus.cancelled);

    expect(PaymentSplit.fromJson({'discount': 15000, 'principal': 83333.34}).discount, 15000);
    expect(LedgerEntry.fromJson({'id': 'x', 'type': 'loan_cancelled', 'date': '2027-01-05', 'amount': 1}).type,
        LedgerType.loanCancelled);
  });

  test('HTTP: settlement quote, settle with key, cancel', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter((o) {
      if (o.path.endsWith('/settlement')) {
        return (200, {'success': true, 'data': {'settlement': {
          'date': '2027-01-05', 'charges': 0, 'penalty': 0, 'interest': 18000, 'principal': 100000, 'total': 118000, 'maxDiscount': 18000,
        }}});
      }
      if (o.path.endsWith('/settle')) {
        return (201, {'success': true, 'data': {
          'payment': {'id': 'p', 'type': 'payment', 'date': '2027-01-05', 'amount': 100000, 'allocation': {'discount': 18000}},
          'loan': savedJson(status: 'closed'),
        }});
      }
      return (200, {'success': true, 'data': {'loan': savedJson(status: 'cancelled')}});
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = adapter;
    final repo = PaymentsRepositoryImpl(DioClient(storage: SecureStorage(), dio: dio));

    expect((await repo.settlementQuote('l1', date: DateTime(2027, 1, 5))).total, 118000);
    expect(adapter.requests.last.path, '/loans/l1/settlement');
    expect(adapter.requests.last.queryParameters, {'date': '2027-01-05'});

    final r = await repo.settleLoan('l1',
        date: DateTime(2027, 1, 5), discount: 18000, mode: PaymentMode.bank, idempotencyKey: 'settle-123456');
    expect(r.loan.status, LoanStatus.closed);
    expect(adapter.requests.last.data, {'date': '2027-01-05', 'discount': 18000.0, 'mode': 'bank'});
    expect(adapter.requests.last.headers['Idempotency-Key'], 'settle-123456');

    expect((await repo.cancelLoan('l1', reason: ' wrong ')).status, LoanStatus.cancelled);
    expect(adapter.requests.last.path, '/loans/l1/cancel');
    expect(adapter.requests.last.data, {'reason': 'wrong'});
  });

  group('widgets', () {
    Future<FakePaymentsRepository> openLoan(WidgetTester tester) async {
      final payments = FakePaymentsRepository(loanAfter: (_) => activeLoan())
        ..afterSettle = closedLoan
        ..afterCancel = () => cancelledLoan('Wrong borrower');
      await pumpLoansApp(tester, [activeLoan()], payments: payments);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      return payments;
    }

    Future<void> menu(WidgetTester tester, String item) async {
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      await tester.tap(find.text(item));
      await tester.pumpAndSettle();
    }

    testWidgets('settle with all interest let go: loan closes', (tester) async {
      final payments = await openLoan(tester);
      await menu(tester, 'Settle loan early');
      expect(find.text('Total to close'), findsOneWidget);
      expect(find.text('₹1,18,000'), findsWidgets);

      await tester.tap(find.text('All interest ₹18,000'));
      await tester.pumpAndSettle();
      final settle = find.widgetWithText(FilledButton, 'Collect ₹1,00,000 and close loan');
      expect(settle, findsOneWidget);
      await tester.tap(settle);
      await tester.pumpAndSettle();

      expect(payments.settles.single.discount, 18000);
      expect(find.text('Loan closed · ₹1,00,000 received, ₹18,000 discount'), findsOneWidget);
      expect(find.text('Loan closed'), findsOneWidget); // header
      expect(find.widgetWithText(FilledButton, 'Collect payment'), findsNothing);
      // Closed: the menu only shares the statement (Step C), no settle / cancel.
      await tester.tap(find.byTooltip('More'));
      await tester.pumpAndSettle();
      expect(find.text('Share statement'), findsOneWidget);
      expect(find.text('Settle loan early'), findsNothing);
    });

    // BUG-15 (fixed): on a small phone with the keyboard open
    // the "Collect … and close loan" button of the Settle sheet was below the fold.
    testWidgets('small phone: the Settle button is pinned in sight (BUG-15)', (tester) async {
      final payments = await openLoan(tester);
      tester.view.physicalSize = const Size(640, 1136); // 320 × 568
      tester.view.devicePixelRatio = 2;
      await tester.pumpAndSettle();
      await menu(tester, 'Settle loan early');
      tester.view.viewInsets = const FakeViewPadding(bottom: 500); // keyboard
      addTearDown(tester.view.resetViewInsets);
      await tester.pumpAndSettle();
      // The form scrolls in the small space left; bring the chip into sight first.
      await tester.ensureVisible(find.text('All interest ₹18,000'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('All interest ₹18,000'));
      await tester.pumpAndSettle();

      final button = find.widgetWithText(FilledButton, 'Collect ₹1,00,000 and close loan');
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      final keyboardTop = screen.height - 500 / tester.view.devicePixelRatio;
      expect(tester.getRect(button).bottom, lessThanOrEqualTo(keyboardTop));
      expect(tester.getRect(button).top, greaterThanOrEqualTo(0));
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(payments.settles.single.discount, 18000);
    });

    testWidgets('discount above the interest left is stopped on the phone', (tester) async {
      await openLoan(tester);
      await menu(tester, 'Settle loan early');
      await tester.enterText(find.widgetWithText(TextField, 'Discount'), '18001');
      await tester.pumpAndSettle();
      expect(find.textContaining('Discount can be at most ₹18,000'), findsOneWidget);
      final button = find.byWidgetPredicate((w) => w is FilledButton && w.onPressed == null);
      expect(button, findsOneWidget);
    });

    testWidgets('cancel with a reason: shown as cancelled, no more collecting', (tester) async {
      final payments = await openLoan(tester);
      await menu(tester, 'Cancel loan');
      final confirm = find.widgetWithText(FilledButton, 'Cancel loan');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull);
      await tester.enterText(find.byType(TextField).last, 'Wrong borrower');
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(payments.cancels.single, 'Wrong borrower');
      expect(find.text('Loan cancelled'), findsWidgets); // header + history
      expect(find.text('Cancelled · Wrong borrower'), findsOneWidget);
      expect(find.widgetWithText(FilledButton, 'Collect payment'), findsNothing);
    });

    testWidgets('cancel refused (has payments): the reason is shown, loan kept', (tester) async {
      final payments = await openLoan(tester);
      payments.failCancelWith = ApiException(
        'This loan already has payments, so it cannot be cancelled. Undo them first, or settle it.',
        statusCode: 409,
        code: 'LOAN_HAS_PAYMENTS',
      );
      await menu(tester, 'Cancel loan');
      await tester.enterText(find.byType(TextField).last, 'Wrong borrower');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Cancel loan'));
      await tester.pumpAndSettle();
      expect(find.textContaining('already has payments'), findsOneWidget);
      await tester.tap(find.text('Keep loan'));
      await tester.pumpAndSettle();
      expect(find.text('Still to collect'), findsOneWidget);
    });

    testWidgets('Cancelled tab appears when there are cancelled loans', (tester) async {
      await pumpLoansApp(tester, [activeLoan(), saved(savedJson(id: 'l2', number: 'Loan-2', name: 'Old', status: 'cancelled'))]);
      expect(find.text('Cancelled'), findsOneWidget);
      await tester.tap(find.text('Cancelled'));
      await tester.pumpAndSettle();
      expect(find.text('Old'), findsOneWidget);
    });
  });
}
