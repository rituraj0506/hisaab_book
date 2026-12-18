// Correct a saved loan before any payment (owner, 18 Dec 2026; tracker
// LOAN_CORRECTION_TRACKER.md): the Give loan form, filled from the loan.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/features/loans/data/models/loan_correction.dart';
import 'package:hisabbook/features/loans/data/models/loan_draft.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/loans/presentation/cubits/create_loan_cubit.dart';

import 'loan_create_test.dart' show FakeLoansRepository;
import 'loan_view_test.dart' show pumpLoansApp, savedJson;

/// A saved loan with everything the form can hold.
Map<String, dynamic> fullJson({
  String firstDueOn = '2027-01-03',
  int grace = 0,
}) => {
  ...savedJson(),
  'loanNumber': 'Loan-5',
  'note': 'Shop',
  'interest': {
    'mode': 'rate',
    'method': 'flat',
    'ratePercent': 5,
    'ratePer': 'month',
    'amount': null,
  },
  'upfrontInterest': false,
  'firstDueOn': firstDueOn,
  'firstDueGraceDays': grace,
  'charges': [
    {'name': 'File charge', 'amount': 200, 'percent': null},
    {'name': 'Processing fee', 'amount': 250, 'percent': 2.5},
  ],
  'chargesCollection': 'separate',
  'penalty': {'amount': 100, 'graceDays': 3},
  'assignedTo': 'Sharma Motors',
  'purpose': 'battery',
  'asset': {
    'vehicleNumber': 'UP 32 AB 1234',
    'chassisNumber': null,
    'details': 'Exide',
  },
};

void main() {
  group('the form filled from a loan', () {
    test(
      'every saved value comes back; the usual first EMI is left automatic',
      () {
        final d = draftFromLoan(LoanPreview.fromJson(fullJson()));
        final j = d.toJson();
        expect(j['borrowerId'], 'b1');
        expect(j['principal'], 100000);
        expect(j['givenOn'], '2026-12-03');
        expect(j['loanNumber'], 'Loan-5');
        expect(j['note'], 'Shop');
        expect(j['interest'], {
          'mode': 'rate',
          'method': 'flat',
          'ratePercent': 5,
          'ratePer': 'month',
        });
        expect(j['emi'], {
          'count': 12,
          'frequency': 'monthly',
        }); // 3 Jan = usual: automatic
        expect(j['charges'], [
          {'name': 'File charge', 'amount': 200},
          {'name': 'Processing fee', 'percent': 2.5},
        ]);
        expect(j['chargesCollection'], 'separate');
        expect(j['penalty'], {'amount': 100, 'graceDays': 3});
        expect(j['assignedTo'], 'Sharma Motors');
        expect(j['purpose'], 'battery');
        expect(j['asset'], {
          'vehicleNumber': 'UP 32 AB 1234',
          'details': 'Exide',
        });
      },
    );

    test('a later first EMI keeps its date and the grace choice', () {
      final withGrace = draftFromLoan(
        LoanPreview.fromJson(fullJson(firstDueOn: '2027-01-13', grace: 10)),
      );
      expect(withGrace.toJson()['emi'], {
        'count': 12,
        'frequency': 'monthly',
        'firstDueOn': '2027-01-13',
        'firstDueGrace': true,
      });
      final charged = draftFromLoan(
        LoanPreview.fromJson(fullJson(firstDueOn: '2027-01-13')),
      );
      expect((charged.toJson()['emi'] as Map)['firstDueGrace'], false);
    });

    test('usual first EMI: month end, weekly, daily on chosen days', () {
      expect(
        usualFirstDue(DateTime(2027, 1, 31), Frequency.monthly, {}),
        DateTime(2027, 2, 28),
      );
      expect(
        usualFirstDue(DateTime(2026, 12, 16), Frequency.monthly, {}),
        DateTime(2027, 1, 16),
      );
      expect(
        usualFirstDue(DateTime(2026, 12, 16), Frequency.weekly, {}),
        DateTime(2026, 12, 23),
      );
      // Fri 18 Dec 2026, collection Mon–Fri: next is Mon 21 Dec.
      expect(
        usualFirstDue(DateTime(2026, 12, 18), Frequency.daily, {1, 2, 3, 4, 5}),
        DateTime(2026, 12, 21),
      );
    });

    test('a 31 Jan loan whose first EMI is 28 Feb stays automatic (no day-28 anchor)', () {
      final l = LoanPreview.fromJson({
        ...fullJson(firstDueOn: '2027-02-28'),
        'givenOn': '2027-01-31',
      });
      expect(
        (draftFromLoan(l).toJson()['emi'] as Map).containsKey('firstDueOn'),
        isFalse,
      );
    });
  });

  group('cubit', () {
    test(
      'correcting: keeps the number, borrower fixed, saves as a correction',
      () async {
        final repo = FakeLoansRepository();
        final loan = LoanPreview.fromJson(fullJson());
        final cubit = CreateLoanCubit(
          repo,
          correcting: loan,
          debounce: Duration.zero,
        );
        addTearDown(cubit.close);
        await cubit.init();
        expect(cubit.state.draft.loanNumber, 'Loan-5'); // not the next number
        expect(cubit.state.borrower?.name, 'Sandeep');

        cubit.update((d) => d.copyWith(principal: 120000.0));
        await Future<void>.delayed(const Duration(milliseconds: 20));
        // Straight to review and save.
        while (cubit.state.step != CreateLoanStep.review) {
          cubit.next();
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        await cubit.save();
        expect(repo.creates, isEmpty);
        expect(repo.corrections.single.$1, 'l1');
        expect(repo.corrections.single.$2.principal, 120000);
        expect(cubit.state.saveStatus, SaveStatus.saved);
      },
    );
  });

  group('loan page', () {
    testWidgets('"Correct loan" is offered only while nothing is paid', (
      tester,
    ) async {
      await pumpLoansApp(tester, [LoanPreview.fromJson(savedJson())]);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Correct loan'), findsOneWidget);
    });

    testWidgets('a loan with a payment has no "Correct loan"', (tester) async {
      await pumpLoansApp(tester, [
        LoanPreview.fromJson({
          ...savedJson(),
          'paidCount': 1,
          'paidTotal': 9833.33,
        }),
      ]);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      expect(find.text('Correct loan'), findsNothing);
      expect(find.text('Cancel loan'), findsOneWidget);
    });

    testWidgets('opens the form titled "Correct Loan-1", filled in', (
      tester,
    ) async {
      await pumpLoansApp(tester, [LoanPreview.fromJson(savedJson())]);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      await tester.tap(find.byType(PopupMenuButton<String>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Correct loan'));
      await tester.pumpAndSettle();
      expect(find.text('Correct Loan-1'), findsOneWidget);
      expect(find.widgetWithText(TextField, '100000'), findsOneWidget);
    });
  });

  test('history lines of a correction read in plain English', () {
    const c = AssetChange(field: 'principal', from: '₹10,000', to: '₹12,000');
    expect('${c.label}: ${c.show(c.from)} → ${c.show(c.to)}', 'Loan amount: ₹10,000 → ₹12,000');
    expect(const AssetChange(field: 'emis').label, 'EMIs');
    expect(const AssetChange(field: 'firstDueGraceDays', to: '10 days').show('10 days'), '10 days');
  });
}
