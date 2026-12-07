// Client requirement R1 (6 Dec 2026): penalty shown and paid apart from the kisht.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/features/collections/data/models/collection_models.dart';
import 'package:hisabbook/features/loans/presentation/widgets/loan_card.dart';
import 'package:hisabbook/features/payments/data/models/payment_models.dart';
import 'package:hisabbook/features/payments/data/payments_repository_impl.dart';
import 'package:hisabbook/features/payments/presentation/cubits/collect_payment_cubit.dart';
import 'package:hisabbook/features/payments/presentation/widgets/collect_payment_sheet.dart';

import 'collections_test.dart'
    show FakeCollectionsRepository, itemJson, pumpCollections;
import 'helpers/fake_adapter.dart';
import 'helpers/fake_payments_repository.dart';
import 'loan_view_test.dart' show pumpLoansApp, saved, savedJson;

/// Loan A with ₹2,000 penalty on kisht 1 (₹1,18,000 kishte + ₹2,000 penalty).
Map<String, dynamic> withPenaltyJson({
  double penaltyLeft = 2000,
  double kishteLeft = 118000,
}) {
  final j = savedJson(
    overdueCount: 1,
    overdueAmount: 9833.33,
    daysOverdue: 40,
    kishtStatuses: ['overdue'],
  );
  final kishte = (j['installments'] as List).cast<Map<String, dynamic>>();
  kishte[0] = {
    ...kishte[0],
    'penalty': 2000,
    'penaltyAuto': 2000,
    'penaltyPaid': 2000 - penaltyLeft,
    'penaltyLeft': penaltyLeft,
    'due': kishteLeft > 0 ? 9833.33 : 0,
    'status': kishteLeft > 0 ? 'overdue' : 'paid',
  };
  return {
    ...j,
    'installments': kishte,
    'kishteLeft': kishteLeft,
    'penaltyLeft': penaltyLeft,
    'penaltyTotal': 2000,
    'penaltyPaid': 2000 - penaltyLeft,
    'penaltyWaived': 0,
    'totalOutstanding': kishteLeft + penaltyLeft,
    if (kishteLeft == 0) ...{
      'overdueCount': 0,
      'overdueAmount': 0,
      'daysOverdue': 0,
      'nextDue': null,
    },
  };
}

void main() {
  group('models', () {
    test(
      'kishte and penalty apart; old answers without kishteLeft still work',
      () {
        final l = saved(withPenaltyJson());
        expect(
          [l.kishteLeft, l.penaltyLeft, l.penaltyTotal, l.totalOutstanding],
          [118000, 2000, 2000, 120000],
        );
        expect(l.onlyPenaltyLeft, isFalse);
        expect(l.installments.first.penaltyLeft, 2000);
        expect(l.installments.first.due, 9833.33); // kisht only

        final old = saved(
          savedJson(),
        ); // no kishteLeft / penaltyLeft in the answer
        expect([old.kishteLeft, old.penaltyLeft], [118000, 0]);

        final only = saved(withPenaltyJson(penaltyLeft: 1500, kishteLeft: 0));
        expect(only.onlyPenaltyLeft, isTrue);
        expect(LoanStanding.of(only).text, 'Only penalty ₹1,500 left');
      },
    );

    test('payment purpose in history entries', () {
      expect(PaymentPurpose.fromJson('penalty'), PaymentPurpose.penalty);
      expect(PaymentPurpose.fromJson('settle'), PaymentPurpose.settle);
      expect(
        PaymentPurpose.fromJson(null),
        PaymentPurpose.kisht,
      ); // older payments
      final e = LedgerEntry.fromJson({
        'id': 'p',
        'type': 'payment',
        'date': '2027-01-05',
        'amount': 500,
        'purpose': 'penalty',
      });
      expect(e.purpose, PaymentPurpose.penalty);
    });

    test('collection item carries penalty apart from "collect now"', () {
      final i = CollectionItem.fromJson({...itemJson(), 'penalty': 100});
      expect([i.penalty, i.collectNow], [100, 3300]);
    });

    test('"received" messages', () {
      LedgerEntry pay(double a, PaymentPurpose p) => LedgerEntry(
        id: 'p',
        type: LedgerType.payment,
        date: DateTime(2027, 1, 5),
        amount: a,
        purpose: p,
      );
      final loan = saved(withPenaltyJson(penaltyLeft: 1500));
      expect(
        paymentResultText((
          payment: pay(500, PaymentPurpose.penalty),
          loan: loan,
        )),
        'Penalty ₹500 received · ₹1,500 penalty left',
      );
      expect(
        paymentResultText((
          payment: pay(9833.33, PaymentPurpose.kisht),
          loan: loan,
        )),
        '₹9,833.33 received · ₹1,18,000 left + penalty ₹1,500',
      );
      expect(
        paymentResultText((
          payment: pay(500, PaymentPurpose.penalty),
          loan: saved(withPenaltyJson(penaltyLeft: 0)),
        )),
        'Penalty ₹500 received · no penalty left',
      );
      expect(
        paymentResultText((
          payment: pay(1100, PaymentPurpose.kisht),
          loan: saved(savedJson()),
        ), from: 'Asha'),
        '₹1,100 from Asha · ₹1,18,000 left',
      );
    });
  });

  test('HTTP: preview and collect send the purpose', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter(
      (o) => o.path.endsWith('/preview')
          ? (
              200,
              {
                'success': true,
                'data': {
                  'preview': {
                    'amount': 500,
                    'date': '2027-01-05',
                    'allocation': {'penalty': 500},
                    'closesLoan': false,
                    'dueBefore': 2000,
                    'dueAfter': 119500,
                  },
                },
              },
            )
          : (
              201,
              {
                'success': true,
                'data': {
                  'payment': {
                    'id': 'p',
                    'type': 'payment',
                    'date': '2027-01-05',
                    'amount': 500,
                    'purpose': 'penalty',
                  },
                  'loan': withPenaltyJson(penaltyLeft: 1500),
                },
              },
            ),
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = PaymentsRepositoryImpl(
      DioClient(storage: SecureStorage(), dio: dio),
    );
    await repo.previewPayment(
      'l1',
      amount: 500,
      date: DateTime(2027, 1, 5),
      purpose: PaymentPurpose.penalty,
    );
    expect(adapter.requests.last.data, {
      'amount': 500.0,
      'date': '2027-01-05',
      'purpose': 'penalty',
    });
    final r = await repo.collectPayment(
      'l1',
      amount: 500,
      date: DateTime(2027, 1, 5),
      mode: PaymentMode.cash,
      idempotencyKey: 'key-12345678',
      purpose: PaymentPurpose.penalty,
    );
    expect((adapter.requests.last.data as Map)['purpose'], 'penalty');
    expect(r.payment.purpose, PaymentPurpose.penalty);
    expect(r.loan.penaltyLeft, 1500);
  });

  test('cubit: switching to penalty clears the amount; preview and save carry the purpose', () async {
    final payments = FakePaymentsRepository(
      loanAfter: (_) => saved(withPenaltyJson()),
    )..penaltyDue = 2000;
    final c = CollectPaymentCubit(
      payments,
      saved(withPenaltyJson()),
      debounce: Duration.zero,
      newIdempotencyKey: () => 'k-123456789',
    );
    c.setAmount(5000);
    c.setPurpose(PaymentPurpose.penalty);
    expect(c.state.amount, isNull);
    expect(c.state.purpose, PaymentPurpose.penalty);
    c.setAmount(500);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(payments.purposes.last, PaymentPurpose.penalty);
    expect(c.state.preview!.split.penalty, 500);
    await c.save();
    expect(payments.purposes.last, PaymentPurpose.penalty);
    expect(payments.penaltyDue, 1500);
    await c.close();
  });

  group('screens', () {
    Future<FakePaymentsRepository> openLoan(
      WidgetTester tester,
      Map<String, dynamic> json,
    ) async {
      final payments = FakePaymentsRepository(loanAfter: (_) => saved(json))
        ..penaltyDue = (json['penaltyLeft'] as num).toDouble()
        ..loanAfterPenalty = (left) => saved(
          withPenaltyJson(
            penaltyLeft: left,
            kishteLeft: (json['kishteLeft'] as num).toDouble(),
          ),
        );
      await pumpLoansApp(tester, [saved(json)], payments: payments);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      return payments;
    }

    testWidgets('loan page: kishte and penalty on their own lines', (
      tester,
    ) async {
      await openLoan(tester, withPenaltyJson());
      expect(
        find.text('₹1,20,000'),
        findsOneWidget,
      ); // still to collect, all of it
      expect(find.text('Kishte ₹1,18,000'), findsOneWidget);
      expect(find.text('Penalty ₹2,000'), findsOneWidget);
    });

    testWidgets(
      'Collect: penalty not inside any kisht chip; "Collect penalty" pays ₹500 of ₹2,000',
      (tester) async {
        final payments = await openLoan(tester, withPenaltyJson());
        await tester.tap(find.widgetWithText(FilledButton, 'Collect payment'));
        await tester.pumpAndSettle();

        expect(find.text('Paying for'), findsOneWidget);
        expect(find.text('Penalty due ₹2,000'), findsOneWidget);
        expect(
          find.text('Not part of the kisht. Collected separately.'),
          findsOneWidget,
        );
        expect(find.text('Late ₹9,833.33'), findsOneWidget); // kisht only
        expect(find.text('All kishte ₹1,18,000'), findsOneWidget);
        expect(
          find.textContaining('₹11,833.33'),
          findsNothing,
        ); // never kisht + penalty

        await tester.tap(find.text('Collect penalty'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextField, 'Penalty received'),
          findsOneWidget,
        );
        expect(find.text('All penalty ₹2,000'), findsOneWidget);
        expect(find.text('Late ₹9,833.33'), findsNothing);

        await tester.enterText(
          find.widgetWithText(TextField, 'Penalty received'),
          '500',
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 500));
        expect(find.text('Penalty left after this'), findsOneWidget);
        expect(find.text('₹1,500'), findsWidgets);

        await tester.tap(
          find.widgetWithText(FilledButton, 'Collect penalty ₹500'),
        );
        await tester.pumpAndSettle();
        expect(payments.purposes.last, PaymentPurpose.penalty);
        expect(payments.collects.single.amount, 500);
        expect(
          find.text('Penalty ₹500 received · ₹1,500 penalty left'),
          findsOneWidget,
        );
        expect(find.text('Penalty received'), findsOneWidget); // history
      },
    );

    testWidgets(
      'more penalty than is left: the server message shows, cannot save',
      (tester) async {
        await openLoan(tester, withPenaltyJson());
        await tester.tap(find.widgetWithText(FilledButton, 'Collect payment'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Collect penalty'));
        await tester.pumpAndSettle();
        await tester.enterText(
          find.widgetWithText(TextField, 'Penalty received'),
          '2500',
        );
        await tester.pumpAndSettle(const Duration(milliseconds: 500));
        expect(
          find.text('Penalty left is ₹2000.00. Enter ₹2000.00 or less.'),
          findsOneWidget,
        );
        final button = tester.widget<FilledButton>(
          find.widgetWithText(FilledButton, 'Collect penalty ₹2,500'),
        );
        expect(button.onPressed, isNull);
      },
    );

    testWidgets(
      'only penalty left: the sheet opens on Penalty; Kisht cannot be chosen',
      (tester) async {
        await openLoan(
          tester,
          withPenaltyJson(penaltyLeft: 1500, kishteLeft: 0),
        );
        expect(find.text('Kishte all paid'), findsOneWidget);
        await tester.tap(find.widgetWithText(FilledButton, 'Collect payment'));
        await tester.pumpAndSettle();
        expect(
          find.widgetWithText(TextField, 'Penalty received'),
          findsOneWidget,
        );
        expect(
          find.text('All kishte are paid; only penalty is left.'),
          findsNothing,
        ); // penalty mode text instead
        final seg = tester.widget<SegmentedButton<PaymentPurpose>>(
          find.byType(SegmentedButton<PaymentPurpose>),
        );
        expect(
          seg.segments
              .firstWhere((s) => s.value == PaymentPurpose.kisht)
              .enabled,
          isFalse,
        );
        expect(seg.selected, {PaymentPurpose.penalty});
      },
    );

    testWidgets(
      'kisht sheet: the amount is the kisht only; penalty in its own box',
      (tester) async {
        await openLoan(tester, withPenaltyJson());
        await tester.drag(find.text('KISHTE (12)'), const Offset(0, -400));
        await tester.pumpAndSettle();
        await tester.tap(find.bySemanticsLabel(RegExp(r'^Kisht 1,')));
        await tester.pumpAndSettle();
        expect(find.text('₹9,833.33'), findsWidgets); // to collect: kisht only
        expect(find.text('PENALTY · COLLECTED SEPARATELY'), findsOneWidget);
        expect(find.text('Penalty (late)'), findsOneWidget);
        expect(find.text('Penalty left'), findsOneWidget);
        expect(find.text('₹11,833.33'), findsNothing);
      },
    );

    testWidgets('loans list: "Only penalty ₹X left"', (tester) async {
      await pumpLoansApp(tester, [
        saved(withPenaltyJson(penaltyLeft: 1500, kishteLeft: 0)),
      ]);
      expect(find.text('Only penalty ₹1,500 left'), findsOneWidget);
    });

    testWidgets('Collections card: penalty pending on its own line', (
      tester,
    ) async {
      await pumpCollections(
        tester,
        FakeCollectionsRepository({
          CollectionView.today: [
            {...itemJson(), 'penalty': 100},
          ],
        }),
      );
      expect(
        find.text('Penalty ₹100 pending (paid separately)'),
        findsOneWidget,
      );
      expect(
        find.widgetWithText(FilledButton, 'Collect ₹3,300'),
        findsOneWidget,
      ); // without penalty
    });
  });
}
