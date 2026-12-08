// Module 6 (penalty) in the app: the add / waive dialog sends the change once.
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';
import 'package:hisabbook/features/payments/presentation/widgets/penalty_dialog.dart';

import 'helpers/fake_payments_repository.dart';
import 'loan_payment_test.dart' show loanAAfter;

Future<FakePaymentsRepository> openDialog(WidgetTester tester) async {
  final repo = FakePaymentsRepository(loanAfter: loanAAfter);
  await tester.pumpWidget(
    RepositoryProvider<PaymentsRepository>.value(
      value: repo,
      child: MaterialApp(
        theme: AppTheme.light,
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              onPressed: () => PenaltyDialog.show(
                context,
                loanId: 'l1',
                action: PenaltyAction.add,
                kishtNo: 1,
              ),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  await tester.enterText(find.widgetWithText(TextField, 'Amount'), '50');
  await tester.enterText(find.widgetWithText(TextField, 'Why?'), 'Came late again');
  await tester.pump();
  return repo;
}

void main() {
  // Two quick taps: the button turns off at once, so only one change is sent.
  testWidgets('Save tapped twice quickly: the penalty is sent once', (tester) async {
    final repo = await openDialog(tester);
    final save = find.byType(FilledButton).last;
    await tester.tap(save);
    await tester.tap(save, warnIfMissed: false);
    await tester.pumpAndSettle();
    expect(repo.penalties, hasLength(1));
  });

  // BUG-13 (fixed): a retry after a timeout must not add the penalty twice — the dialog
  // keeps one key and the server answers the second try with the first change.
  testWidgets('Save again after an error sends the same key', (tester) async {
    final repo = await openDialog(tester);
    repo.failPenaltyWith = Exception('timeout');
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(find.text('Could not save. Check your internet.'), findsOneWidget);
    await tester.tap(find.byType(FilledButton).last);
    await tester.pumpAndSettle();
    expect(repo.penaltyKeys, hasLength(2));
    expect(repo.penaltyKeys.first, isNotNull);
    expect(repo.penaltyKeys.last, repo.penaltyKeys.first);
    expect(repo.penalties, hasLength(1));
  });
}
