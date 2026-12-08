// Step 5 (Flutter) — penalty: parsing, HTTP, kisht sheet add / waive, byaj card.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/payments/data/models/payment_models.dart';
import 'package:hisabbook/features/payments/data/payments_repository_impl.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';

import 'helpers/fake_adapter.dart';
import 'helpers/fake_payments_repository.dart';
import 'loan_view_test.dart' show pumpLoansApp, saved, savedJson;

/// Loan A with kisht 1 late and carrying a ₹500 penalty (some of it maybe waived).
LoanPreview lateWithPenalty({double waived = 0, double added = 0}) {
  final json = savedJson(overdueCount: 1, overdueAmount: 10333.33 - waived, daysOverdue: 5, kishtStatuses: ['overdue']);
  final k = (json['installments'] as List).first as Map<String, dynamic>;
  k
    ..['penalty'] = 500 + added
    ..['penaltyAuto'] = 500
    ..['penaltyAdded'] = added
    ..['penaltyWaived'] = waived
    ..['penaltyPaid'] = 0
    ..['due'] = 9833.33 + 500 + added - waived;
  return saved(json);
}

void main() {
  test('kisht penalty fields and what is left', () {
    final k = lateWithPenalty(waived: 200, added: 100).installments.first;
    expect([k.penalty, k.penaltyAuto, k.penaltyAdded, k.penaltyWaived], [600, 500, 100, 200]);
    expect(k.penaltyLeft, 400);
  });

  test('byaj penalty on the loan, and penalty ledger entries', () {
    final l = LoanPreview.fromJson({
      'kind': 'byaj', 'principal': 50000, 'givenOn': '2026-12-03', 'payout': 50000,
      'byajPenalty': {'lateMonths': 2, 'total': 200, 'paid': 0, 'waived': 50, 'due': 150},
    });
    expect([l.byajLateMonths, l.byajPenaltyTotal, l.byajPenaltyWaived, l.byajPenaltyDue], [2, 200, 50, 150]);

    final e = LedgerEntry.fromJson({
      'id': 'x', 'type': 'penalty_waived', 'date': '2027-01-05', 'amount': 300,
      'kishtNo': 1, 'reason': 'Regular customer', 'allocation': null,
    });
    expect(e.type, LedgerType.penaltyWaived);
    expect(e.kishtNo, 1);
  });

  test('adjustPenalty sends action, amount, kisht and reason', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter((o) => (200, {'success': true, 'data': {'loan': savedJson()}}));
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = adapter;
    final repo = PaymentsRepositoryImpl(DioClient(storage: SecureStorage(), dio: dio));

    await repo.adjustPenalty('l1', action: PenaltyAction.waive, amount: 300, kishtNo: 1, reason: ' paid next day ');
    expect(adapter.requests.last.path, '/loans/l1/penalties');
    expect(adapter.requests.last.data, {'action': 'waive', 'amount': 300.0, 'kishtNo': 1, 'reason': 'paid next day'});

    await repo.adjustPenalty('l1', action: PenaltyAction.add, amount: 50, reason: 'visit');
    expect(adapter.requests.last.data, {'action': 'add', 'amount': 50.0, 'reason': 'visit'}); // byaj: no kisht
    expect(adapter.requests.last.headers['Idempotency-Key'], isNull);

    // BUG-13: the dialog's key goes as a header.
    await repo.adjustPenalty('l1', action: PenaltyAction.add, amount: 50, kishtNo: 1, reason: 'visit', idempotencyKey: 'pen-key-123456');
    expect(adapter.requests.last.headers['Idempotency-Key'], 'pen-key-123456');
  });

  group('widgets', () {
    Future<FakePaymentsRepository> openKisht1(WidgetTester tester) async {
      final payments = FakePaymentsRepository(loanAfter: (_) => lateWithPenalty())
        ..afterPenalty = (action, amount, _) =>
            action == PenaltyAction.waive ? lateWithPenalty(waived: amount) : lateWithPenalty(added: amount);
      await pumpLoansApp(tester, [lateWithPenalty()], payments: payments);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('#1'));
      await tester.pumpAndSettle();
      return payments;
    }

    testWidgets('kisht sheet shows the late penalty; waive all of it with a reason', (tester) async {
      final payments = await openKisht1(tester);
      expect(find.text('Penalty (late)'), findsOneWidget);
      expect(find.text('₹500'), findsWidgets);

      await tester.tap(find.text('Waive penalty'));
      await tester.pumpAndSettle();
      expect(find.text('Waive penalty · kisht 1'), findsOneWidget);
      expect(find.widgetWithText(TextField, '500'), findsOneWidget); // all of it, filled in
      final save = find.widgetWithText(FilledButton, 'Waive penalty');
      expect(tester.widget<FilledButton>(save).onPressed, isNull); // reason needed

      await tester.enterText(find.widgetWithText(TextField, 'Why?'), 'Paid next day');
      await tester.pumpAndSettle();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(payments.penalties.single, (action: PenaltyAction.waive, amount: 500.0, kishtNo: 1, reason: 'Paid next day'));
      expect(find.text('Kisht 1 of 12'), findsNothing); // sheet closed
      expect(find.text('Penalty waived'), findsOneWidget); // in history
      expect(find.text('Reason: Paid next day'), findsOneWidget);
    });

    testWidgets('cannot waive more than is left', (tester) async {
      await openKisht1(tester);
      await tester.tap(find.text('Waive penalty'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, '500'), '501');
      await tester.enterText(find.widgetWithText(TextField, 'Why?'), 'Too much');
      await tester.pumpAndSettle();
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Waive penalty')).onPressed, isNull);
    });

    testWidgets('add penalty on a kisht', (tester) async {
      final payments = await openKisht1(tester);
      await tester.tap(find.text('Add penalty'));
      await tester.pumpAndSettle();
      await tester.enterText(find.widgetWithText(TextField, 'Amount'), '200');
      await tester.enterText(find.widgetWithText(TextField, 'Why?'), 'Second visit');
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Add penalty'));
      await tester.pumpAndSettle();
      expect(payments.penalties.single.amount, 200);
      expect(payments.penalties.single.action, PenaltyAction.add);

      await tester.tap(find.text('#1')); // reopen: shows the added part
      await tester.pumpAndSettle();
      expect(find.text('Penalty added'), findsWidgets);
    });
  });
}
