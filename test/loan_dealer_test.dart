// "Assigned to" (dealer) on loans in the app (client requirement, 16 Dec 2026):
// the lender's own business (AK Finance) or a dealer typed under Other.
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/features/loans/data/models/loan_draft.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/loans/presentation/widgets/assigned_to_fields.dart';

import 'borrower_manage_test.dart' show field;
import 'loan_view_test.dart' show pumpLoansApp, savedJson;

void main() {
  final givenOn = DateTime(2026, 12, 16);

  group('LoanDraft', () {
    test('own loan by default: nothing about a dealer is sent', () {
      final d = LoanDraft(givenOn: givenOn);
      expect(d.dealerChosen, isFalse);
      expect(d.toJson().containsKey('assignedTo'), isFalse);
    });

    test('Other + a name: the trimmed name is sent', () {
      final d = LoanDraft(givenOn: givenOn)
          .copyWith(dealerChosen: true, dealerName: '  Sharma Motors ');
      expect(d.toJson()['assignedTo'], 'Sharma Motors');
    });

    test('Other without a name: "Enter the dealer name"', () {
      final d = LoanDraft(
        givenOn: givenOn,
        principal: 10000,
      ).copyWith(dealerChosen: true, dealerName: '  ');
      expect(d.missing, 'Enter the dealer name');
    });

    test('back to own: a typed name is not sent', () {
      final d = LoanDraft(givenOn: givenOn)
          .copyWith(dealerChosen: true, dealerName: 'Sharma Motors')
          .copyWith(dealerChosen: false);
      expect(d.toJson().containsKey('assignedTo'), isFalse);
    });
  });

  group('LoanPreview', () {
    test('a dealer loan shows the dealer; others show AK Finance', () {
      final dealer = LoanPreview.fromJson({
        ...savedJson(),
        'assignedTo': 'Sharma Motors',
      });
      expect(dealer.assignedTo, 'Sharma Motors');
      expect(dealer.assignedToLabel, 'Sharma Motors');
      final own = LoanPreview.fromJson(savedJson());
      expect(own.assignedTo, isNull);
      expect(own.assignedToLabel, kOwnBusiness);
      expect(kOwnBusiness, 'AK Finance');
    });

    test('history line: "Assigned to: AK Finance → Sharma Motors"', () {
      const c = AssetChange(
        field: 'assignedTo',
        from: null,
        to: 'Sharma Motors',
      );
      expect(
        '${c.label}: ${c.show(c.from)} → ${c.show(c.to)}',
        'Assigned to: AK Finance → Sharma Motors',
      );
    });
  });

  testWidgets('the dealer name field shows only under Other', (tester) async {
    var chosen = false;
    final name = TextEditingController();
    addTearDown(name.dispose);
    Future<void> pump() => tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: AssignedToFields(
            dealerChosen: chosen,
            onDealerChosen: (v) => chosen = v,
            dealerName: name,
          ),
        ),
      ),
    );
    await pump();
    expect(find.text('AK Finance'), findsOneWidget);
    expect(field('Dealer name'), findsNothing);

    await tester.tap(find.text('Other'));
    expect(chosen, isTrue);
    await pump();
    expect(field('Dealer name'), findsOneWidget);
  });

  group('loan page', () {
    testWidgets('shows "Assigned to"; the edit sheet saves only the dealer', (
      tester,
    ) async {
      final repo = await pumpLoansApp(tester, [
        LoanPreview.fromJson(savedJson()),
      ]);
      repo.afterAsset = (id, changes) =>
          LoanPreview.fromJson({...savedJson(), 'assignedTo': 'Sharma Motors'});
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      expect(find.text('Assigned to'), findsOneWidget);

      await tester.tap(find.text('Add purpose / vehicle number'));
      await tester.pumpAndSettle();
      expect(find.text('Assigned to, purpose & vehicle'), findsOneWidget);

      final choice = find.byKey(const Key('assigned-to-choice'));
      await tester.tap(
        find.descendant(of: choice, matching: find.text('Other')),
      );
      await tester.pump();
      // No name yet: Save is off.
      final save = find.widgetWithText(FilledButton, 'Save');
      expect(tester.widget<FilledButton>(save).onPressed, isNull);

      await tester.enterText(field('Dealer name'), ' Sharma Motors ');
      await tester.pump();
      await tester.tap(save);
      await tester.pumpAndSettle();

      expect(repo.assetEdits.single.$2, {'assignedTo': 'Sharma Motors'});
      expect(find.text('Sharma Motors'), findsOneWidget);
    });

    testWidgets(
      'a dealer loan can be moved back to AK Finance (sent as null)',
      (tester) async {
        final repo = await pumpLoansApp(tester, [
          LoanPreview.fromJson({
            ...savedJson(),
            'purpose': 'battery',
            'assignedTo': 'Sharma Motors',
          }),
        ]);
        repo.afterAsset = (id, changes) =>
            LoanPreview.fromJson({...savedJson(), 'purpose': 'battery'});
        await tester.tap(find.text('Sandeep'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Edit'));
        await tester.pumpAndSettle();
        final choice = find.byKey(const Key('assigned-to-choice'));
        await tester.tap(
          find.descendant(of: choice, matching: find.text('AK Finance')),
        );
        await tester.pump();
        await tester.tap(find.widgetWithText(FilledButton, 'Save'));
        await tester.pumpAndSettle();
        expect(repo.assetEdits.single.$2, {'assignedTo': null});
      },
    );
  });

  group('loans list', () {
    List<LoanPreview> loans() => [
      LoanPreview.fromJson({
        ...savedJson(id: 'l1', number: 'Loan-1', name: 'Ram'),
        'assignedTo': 'Sharma Motors',
      }),
      LoanPreview.fromJson(
        savedJson(id: 'l2', number: 'Loan-2', name: 'Shyam'),
      ),
    ];

    testWidgets(
      '"Assigned to: AK Finance" lists only own loans; All again lists every loan',
      (tester) async {
        final repo = await pumpLoansApp(tester, loans());
        expect(find.text('Ram'), findsOneWidget);
        expect(find.text('Shyam'), findsOneWidget);
        expect(find.text('Assigned to: All'), findsOneWidget);

        await tester.tap(find.byKey(const Key('loans-assigned-to')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'AK Finance'));
        await tester.pumpAndSettle();

        expect(repo.assignedToAsked.last, 'self');
        expect(find.text('Assigned to: AK Finance'), findsOneWidget);
        expect(find.text('Ram'), findsNothing);
        expect(find.text('Shyam'), findsOneWidget);

        await tester.tap(find.byKey(const Key('loans-assigned-to')));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(ListTile, 'All'));
        await tester.pumpAndSettle();
        expect(repo.assignedToAsked.last, isNull);
        expect(find.text('Ram'), findsOneWidget);
      },
    );
  });
}
