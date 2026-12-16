import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/features/documents/statement.dart';
import 'package:hisabbook/features/loans/data/models/loan_draft.dart';
import 'package:hisabbook/features/loans/data/models/loan_preview.dart';
import 'package:hisabbook/features/loans/presentation/widgets/first_due_grace_choice.dart';

/// First EMI later than usual (client requirement, 16 Dec 2026): grace keeps
/// the EMI as usual, or interest is charged for the extra days.
void main() {
  final givenOn = DateTime(2026, 12, 16);

  group('LoanDraft body', () {
    test('a chosen first EMI date sends grace, selected by default', () {
      final d = LoanDraft(givenOn: givenOn, firstDueOn: DateTime(2027, 1, 26));
      final emi = d.toJson()['emi'] as Map;
      expect(emi['firstDueOn'], '2027-01-26');
      expect(emi['firstDueGrace'], true);
    });

    test('"Charge interest" sends false', () {
      final d = LoanDraft(
        givenOn: givenOn,
        firstDueOn: DateTime(2027, 1, 26),
      ).copyWith(firstDueGrace: false);
      expect((d.toJson()['emi'] as Map)['firstDueGrace'], false);
    });

    test('automatic first EMI: nothing about grace is sent', () {
      final emi = LoanDraft(givenOn: givenOn).toJson()['emi'] as Map;
      expect(emi.containsKey('firstDueGrace'), false);
    });
  });

  group('LoanPreview', () {
    Map<String, dynamic> json({Object? choice, int grace = 0}) => {
      'kind': 'emi',
      'principal': 10000,
      'givenOn': '2026-12-16',
      'installmentCount': 12,
      'installmentAmount': 1333.33,
      'firstDueOn': '2027-01-26',
      'firstDueGraceDays': grace,
      'firstDueChoice': ?choice,
    };

    test('reads the choice and the grace days', () {
      final p = LoanPreview.fromJson(
        json(
          grace: 10,
          choice: {
            'lateDays': 10,
            'grace': true,
            'withGrace': {'installmentAmount': 1333.33},
            'withoutGrace': {'installmentAmount': 1347.22},
          },
        ),
      );
      expect(p.firstDueGraceDays, 10);
      expect(p.firstDueGraceText, '10 days (no extra interest)');
      expect(
        p.firstDueChoice,
        const FirstDueChoice(
          lateDays: 10,
          grace: true,
          withGraceEmi: 1333.33,
          withoutGraceEmi: 1347.22,
        ),
      );
    });

    test('older loans and servers: no grace, no choice', () {
      final p = LoanPreview.fromJson(json()..remove('firstDueGraceDays'));
      expect(p.firstDueGraceDays, 0);
      expect(p.firstDueGraceText, isNull);
      expect(p.firstDueChoice, isNull);
    });

    test('the statement PDF lists the grace period', () {
      final withGrace = LoanPreview.fromJson(json(grace: 10));
      expect(
        loanFacts(withGrace),
        contains(('Grace period', '10 days (no extra interest)')),
      );
      final without = LoanPreview.fromJson(json());
      expect(
        loanFacts(without).map((f) => f.$1),
        isNot(contains('Grace period')),
      );
    });
  });

  testWidgets('the choice shows both EMIs and reports the tap', (tester) async {
    bool? picked;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FirstDueGraceChoice(
            choice: const FirstDueChoice(
              lateDays: 10,
              grace: true,
              withGraceEmi: 1333.33,
              withoutGraceEmi: 1347.22,
            ),
            count: 12,
            grace: true,
            onChanged: (g) => picked = g,
          ),
        ),
      ),
    );

    expect(find.text('First EMI is 10 days later than usual'), findsOneWidget);
    expect(find.text('Grace period — keep EMI the same'), findsOneWidget);
    expect(find.text('Charge interest for the extra days'), findsOneWidget);
    expect(find.textContaining('1,333.33 × 12'), findsOneWidget);
    expect(find.textContaining('1,347.22 × 12'), findsOneWidget);

    await tester.tap(find.byKey(const Key('grace-charge-interest')));
    expect(picked, false);
    await tester.tap(find.byKey(const Key('grace-keep-emi')));
    expect(picked, true);
  });
}
