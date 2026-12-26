// Step 4 (Flutter) — collecting payments: models, HTTP, cubit (split preview,
// save once), the Collect sheet, history and undo on the loan page.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/payments/data/models/payment_models.dart';
import 'package:hisabbook/features/payments/data/payments_repository_impl.dart';
import 'package:hisabbook/features/payments/presentation/cubits/collect_payment_cubit.dart';

import 'helpers/fake_adapter.dart';
import 'helpers/fake_payments_repository.dart';
import 'loan_view_test.dart' show pumpLoansApp, saved, savedJson;
import 'staff_collect_test.dart' show collection;

/// Loan A after `paid` rupees: outstanding and progress move, the rest stays.
LoanPreview loanAAfter(double paid, {int overdueCount = 2}) {
  final json = savedJson(overdueCount: paid >= 19666.66 ? 0 : overdueCount, overdueAmount: 19666.66 - paid);
  json['totalOutstanding'] = 118000 - paid;
  json['paidTotal'] = paid;
  json['percentRepaid'] = (paid * 100 / 118000).floor();
  if (paid >= 118000) json['status'] = 'closed';
  return saved(json);
}

Map<String, dynamic> entryJson({
  String id = 'p1',
  String type = 'payment',
  double amount = 5000,
  bool canUndo = true,
  bool reversed = false,
}) => {
  'id': id,
  'type': type,
  'date': '2027-01-05',
  'amount': amount,
  'mode': type == 'payment' ? 'upi' : null,
  'note': 'ref 123',
  'allocation': type == 'disbursal'
      ? null
      : {
          'charges': 0,
          'penalty': 0,
          'interest': 1500,
          'principal': 3500,
          'kishte': [
            {'no': 1, 'penalty': 0, 'interest': 1500, 'principal': 3500},
          ],
        },
  'reversed': reversed,
  'reason': reversed ? 'Entered twice' : null,
  'canUndo': canUndo,
};

void main() {
  // -------------------------------------------------------------------------
  group('models', () {
    test('ledger entry: payment with split, mode, undo flag', () {
      final e = LedgerEntry.fromJson(entryJson());
      expect(e.type, LedgerType.payment);
      expect(e.mode, PaymentMode.upi);
      expect(e.split!.kishte.single.total, 5000);
      expect(e.canUndo, isTrue);
    });

    test('disbursal has no split; reversal type; undone payment', () {
      expect(LedgerEntry.fromJson(entryJson(type: 'disbursal')).split, isNull);
      expect(LedgerEntry.fromJson(entryJson(type: 'payment_reversal')).type, LedgerType.paymentReversal);
      final undone = LedgerEntry.fromJson(entryJson(reversed: true, canUndo: false));
      expect(undone.reversed, isTrue);
      expect(undone.reason, 'Entered twice');
    });

    test('payment preview', () {
      final p = PaymentPreview.fromJson({
        'amount': 118000,
        'date': '2027-01-05',
        'allocation': {'charges': 0, 'penalty': 0, 'interest': 18000, 'principal': 100000, 'kishte': []},
        'closesLoan': true,
        'dueBefore': 118000,
        'dueAfter': 0,
      });
      expect(p.closesLoan, isTrue);
      expect(p.split.principal, 100000);
    });
  });

  // -------------------------------------------------------------------------
  test('PaymentsRepositoryImpl: paths, bodies and the Idempotency-Key', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter((o) {
      if (o.path.endsWith('/preview')) {
        return (200, {'success': true, 'data': {'preview': {
          'amount': 5000, 'date': '2027-01-05', 'allocation': entryJson()['allocation'],
          'closesLoan': false, 'dueBefore': 118000, 'dueAfter': 113000,
        }}});
      }
      if (o.path.endsWith('/transactions')) {
        return (200, {'success': true, 'data': {'items': [entryJson(), entryJson(id: 'd', type: 'disbursal', amount: 100000)]}});
      }
      if (o.path.endsWith('/undo')) {
        return (200, {'success': true, 'data': {'loan': savedJson()}});
      }
      return (201, {'success': true, 'data': {'payment': entryJson(), 'loan': savedJson()}});
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = adapter;
    final repo = PaymentsRepositoryImpl(DioClient(storage: SecureStorage(), dio: dio));

    final p = await repo.previewPayment('l1', amount: 5000, date: DateTime(2027, 1, 5));
    expect(p.dueAfter, 113000);
    expect(adapter.requests.last.path, '/loans/l1/payments/preview');
    expect(adapter.requests.last.data, {'amount': 5000.0, 'date': '2027-01-05', 'purpose': 'kisht'});

    final r = await repo.collectPayment('l1',
        amount: 5000, date: DateTime(2027, 1, 5), mode: PaymentMode.upi, note: '  ref 123 ', idempotencyKey: 'k-123456789');
    expect(r.payment.id, 'p1');
    expect(r.loan.loanNumber, 'Loan-1');
    expect(adapter.requests.last.path, '/loans/l1/payments');
    expect(adapter.requests.last.data, {'amount': 5000.0, 'date': '2027-01-05', 'mode': 'upi', 'note': 'ref 123', 'purpose': 'kisht'});
    expect(adapter.requests.last.headers['Idempotency-Key'], 'k-123456789');

    await repo.undoPayment('l1', 'p1', reason: ' twice ');
    expect(adapter.requests.last.path, '/loans/l1/payments/p1/undo');
    expect(adapter.requests.last.data, {'reason': 'twice'});

    final h = await repo.history('l1');
    expect(h.map((e) => e.type), [LedgerType.payment, LedgerType.disbursal]);
  });

  // -------------------------------------------------------------------------
  group('CollectPaymentCubit', () {
    late FakePaymentsRepository repo;
    CollectPaymentCubit make() => CollectPaymentCubit(
      repo,
      loanAAfter(0),
      today: DateTime(2027, 1, 5),
      debounce: const Duration(milliseconds: 20),
      newIdempotencyKey: () => 'sheet-key',
    );
    // Debounce is 20 ms; wait well past it so a busy machine never makes this flaky.
    Future<void> settle() => Future<void>.delayed(const Duration(milliseconds: 250));
    setUp(() => repo = FakePaymentsRepository(loanAfter: loanAAfter));

    test('starts with today and Cash; nothing asked until an amount', () async {
      final c = make();
      expect(c.state.date, DateTime(2027, 1, 5));
      expect(c.state.mode, PaymentMode.cash);
      c.setAmount(0);
      await settle();
      expect(repo.previews, isEmpty);
      expect(c.state.canSave, isFalse);
      await c.close();
    });

    test('typing quickly: one split request after the pause', () async {
      final c = make()
        ..setAmount(5)
        ..setAmount(50)
        ..setAmount(5000);
      expect(c.state.splitStatus, SplitStatus.loading);
      expect(c.state.canSave, isFalse);
      await settle();
      expect(repo.previews, [5000]);
      expect(c.state.preview!.dueAfter, 113000);
      expect(c.state.canSave, isTrue);
      await c.close();
    });

    test('more than is due: the server message is shown, cannot save', () async {
      final c = make()..setAmount(200000);
      await settle();
      expect(c.state.splitStatus, SplitStatus.failure);
      expect(c.state.splitError, contains('more than the EMIs still due'));
      expect(c.state.canSave, isFalse);
      await c.close();
    });

    test('save sends amount, date, mode, note; a retry uses the same key', () async {
      final c = make()
        ..setAmount(5000)
        ..setMode(PaymentMode.upi)
        ..setNote('ref 9');
      await settle();
      repo.failCollectWith = Exception('timeout');
      await c.save();
      expect(c.state.saveError, contains('Check your internet'));
      await c.save();
      expect(c.state.result!.loan.totalOutstanding, 113000);
      expect(repo.collects.map((x) => x.key), ['sheet-key', 'sheet-key']);
      expect(repo.collects.last, (amount: 5000.0, date: DateTime(2027, 1, 5), mode: PaymentMode.upi, note: 'ref 9', key: 'sheet-key'));
      await c.close();
    });

    test('Collect tapped twice at once: the money is sent once', () async {
      final c = make()..setAmount(5000);
      await settle();
      await Future.wait([c.save(), c.save()]);
      expect(repo.collects, hasLength(1));
      await c.close();
    });

    // BUG-12: after a timeout the lender may change the amount; the key stays (so a saved
    // first try is never doubled) and the server's "already saved" message is shown.
    test('changed amount after a failed try: same key, server message shown', () async {
      final c = make()..setAmount(500);
      await settle();
      repo.failCollectWith = Exception('timeout');
      await c.save();
      c.setAmount(600);
      await settle();
      repo.failCollectWith = ApiException(
        '₹500 was already saved for this loan a moment ago (receipt R-0007). Check History before collecting again.',
        statusCode: 409,
        code: 'PAYMENT_ALREADY_SAVED',
      );
      await c.save();
      expect(c.state.saveError, contains('already saved'));
      expect(repo.collects.map((x) => x.key), ['sheet-key', 'sheet-key']);
      await c.close();
    });

    test('changing the date asks again', () async {
      final c = make()..setAmount(100);
      await settle();
      c.setDate(DateTime(2027, 1, 3, 15, 30));
      expect(c.state.date, DateTime(2027, 1, 3)); // date only
      await settle();
      expect(repo.previews, [100, 100]);
      await c.close();
    });
  });

  // -------------------------------------------------------------------------
  group('Collect on the loan page (widgets)', () {
    Future<FakePaymentsRepository> openLoan(WidgetTester tester, {LoanPreview? loan}) async {
      final payments = FakePaymentsRepository(loanAfter: loanAAfter);
      final l = loan ?? loanAAfter(0);
      await pumpLoansApp(tester, [l], payments: payments);
      if (l.status == LoanStatus.closed) {
        await tester.tap(find.text('Closed'));
        await tester.pumpAndSettle();
      }
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      return payments;
    }

    testWidgets('collect the late amount: split shown, saved, history updated', (tester) async {
      final payments = await openLoan(tester);
      expect(find.text('HISTORY'), findsOneWidget);
      expect(find.text('Loan given'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, 'Collect payment'));
      await tester.pumpAndSettle();
      expect(find.text('Collect payment'), findsWidgets);

      await tester.tap(find.text('Late ₹19,666.66'));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(find.text('Still to collect after this'), findsOneWidget);
      expect(find.text('₹98,333.34'), findsOneWidget);

      await tester.tap(find.text('UPI'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Collect ₹19,666.66'));
      await tester.pumpAndSettle();

      expect(payments.collects.single.amount, 19666.66);
      expect(payments.collects.single.mode, PaymentMode.upi);
      expect(find.text('₹19,666.66 received · ₹98,333.34 left'), findsOneWidget);
      expect(find.text('Received'), findsOneWidget); // history reloaded
      expect(find.text('Undo'), findsOneWidget);
    });

    testWidgets('an employee already collected: warned before the money is entered twice', (tester) async {
      final payments = await openLoan(tester);
      payments.waiting = [collection()];
      payments.entries.add(LedgerEntry.fromJson({
        ...entryJson(),
        'collectedBy': {'employeeId': 'e1', 'name': 'Bina', 'receiptNo': 'C-0005'},
      }));
      await tester.tap(find.widgetWithText(FilledButton, 'Collect payment'));
      await tester.pumpAndSettle();
      expect(find.text('Already collected, waiting for your approval'), findsOneWidget);
      expect(find.text('₹2,200 by Suresh Collector on 25 Dec 2026 · C-0001'), findsOneWidget);
      await tester.tap(find.text('Late ₹19,666.66')); // still possible: only a warning
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, 'Collect ₹19,666.66'));
      await tester.pumpAndSettle();
      expect(find.text('Collected by Bina · C-0005'), findsOneWidget);
    });

    testWidgets('small phone: the Collect button is pinned in sight, no scrolling needed', (tester) async {
      final payments = await openLoan(tester);
      // A small screen (320 × 568) with the keyboard open: the form cannot fit.
      tester.view.physicalSize = const Size(640, 1136);
      tester.view.devicePixelRatio = 2;
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Collect payment'));
      await tester.pumpAndSettle();
      tester.view.viewInsets = const FakeViewPadding(bottom: 500); // keyboard
      addTearDown(tester.view.resetViewInsets);
      await tester.tap(find.text('Late ₹19,666.66'));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));

      final button = find.widgetWithText(FilledButton, 'Collect ₹19,666.66');
      final screen = tester.view.physicalSize / tester.view.devicePixelRatio;
      final keyboardTop = screen.height - 500 / tester.view.devicePixelRatio;
      expect(tester.getRect(button).bottom, lessThanOrEqualTo(keyboardTop)); // above the keyboard
      expect(tester.getRect(button).top, greaterThanOrEqualTo(0));
      // The form itself scrolls (the split card is below the fold) …
      expect(find.byType(SingleChildScrollView), findsWidgets);
      // … and a tap on the pinned button saves at once.
      await tester.tap(button);
      await tester.pumpAndSettle();
      expect(payments.collects.single.amount, 19666.66);
    });

    testWidgets('undo asks why, then the payment shows as undone', (tester) async {
      final payments = await openLoan(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Collect payment'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Amount received'), '5000');
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      await tester.tap(find.widgetWithText(FilledButton, 'Collect ₹5,000'));
      await tester.pumpAndSettle();
      await tester.pump(const Duration(seconds: 9)); // let the "received" snackbar (8 s, has Receipt) go
      await tester.pumpAndSettle();

      await tester.drag(find.text('EMIs (12)'), const Offset(0, -500));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      final confirm = find.widgetWithText(FilledButton, 'Undo payment');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull); // reason needed
      await tester.enterText(find.byType(TextField).last, 'Entered twice');
      await tester.pumpAndSettle();
      await tester.tap(confirm);
      await tester.pumpAndSettle();

      expect(payments.undos.single, (paymentId: 'p1', reason: 'Entered twice'));
      expect(find.text('Payment of ₹5,000 undone'), findsOneWidget);
      expect(find.text('Received (undone)'), findsOneWidget);
      expect(find.text('Reason: Entered twice'), findsOneWidget);
    });

    testWidgets('a closed loan has no Collect button', (tester) async {
      await openLoan(tester, loan: loanAAfter(118000));
      expect(find.widgetWithText(FilledButton, 'Collect payment'), findsNothing);
    });
  });
}
