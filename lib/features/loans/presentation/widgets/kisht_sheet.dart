import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../payments/domain/payments_repository.dart';
import '../../../payments/presentation/widgets/penalty_dialog.dart';
import '../../data/models/loan_preview.dart';
import '../pages/loan_details_page.dart' show kishtColors;
import 'loan_form_widgets.dart';
import 'loan_card.dart' show emiWord;

/// One kisht: when it was due, what it is made of, what is still left.
class KishtSheet extends StatelessWidget {
  const KishtSheet({super.key, required this.loan, required this.kisht});

  final LoanPreview loan;
  final LoanInstallment kisht;

  /// Returns the loan after a penalty change made here, or null.
  static Future<LoanPreview?> show(
    BuildContext context,
    LoanPreview loan,
    LoanInstallment k,
  ) => showModalBottomSheet<LoanPreview>(
    context: context,
    backgroundColor: Colors.white,
    isScrollControlled: true,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => RepositoryProvider.value(
      value: context.read<PaymentsRepository>(),
      child: KishtSheet(loan: loan, kisht: k),
    ),
  );

  Future<void> _change(BuildContext context, PenaltyAction action) async {
    final navigator = Navigator.of(context);
    final updated = await PenaltyDialog.show(
      context,
      loanId: loan.id!,
      action: action,
      kishtNo: kisht.no,
      maxWaive: action == PenaltyAction.waive ? kisht.penaltyLeft : null,
    );
    if (updated != null) navigator.pop(updated);
  }

  @override
  Widget build(BuildContext context) {
    final k = kisht;
    final (fg, bg) = kishtColors(k.status);
    // Whole days by calendar date; at least 1 (the server already said it is late,
    // even if this phone's clock is a little behind).
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final dueDay = DateTime(k.dueOn.year, k.dueOn.month, k.dueOn.day);
    final late = today.difference(dueDay).inDays.clamp(1, 100000);
    final statusText = switch (k.status) {
      KishtStatus.paid => 'Paid',
      KishtStatus.overdue => 'Late by $late ${late == 1 ? 'day' : 'days'}',
      KishtStatus.due => 'Due today',
      KishtStatus.cancelled => 'Cancelled',
      KishtStatus.upcoming =>
        k.partlyPaid ? 'Part paid in advance' : 'Upcoming',
    };
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFD9DCE5),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 16),
            Row(
              children: [
                Expanded(
                  child: Text(
                    '${emiWord(loan)} ${k.no} of ${loan.installmentCount}',
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 5,
                  ),
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    statusText,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w700,
                      color: fg,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 4),
            Text(
              'Due on ${AppTheme.date(k.dueOn)}',
              style: const TextStyle(color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    k.status == KishtStatus.paid ? 'Collected' : 'To collect',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
                  // The kisht only (interest + principal); penalty is below, apart.
                  Text(
                    inr(k.status == KishtStatus.paid ? k.total : k.due),
                    style: const TextStyle(
                      fontSize: 28,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 10),
            AmountLine(label: 'Principal', value: inr(k.principal)),
            AmountLine(
              label: 'Interest',
              value: inr(k.interest),
              valueColor: AppColors.byaj,
            ),
            if (k.paid > 0)
              AmountLine(
                label: 'Paid so far',
                value: inr(k.paid),
                valueColor: AppColors.success,
              ),
            if (k.penalty > 0 || k.penaltyWaived > 0) ...[
              const SizedBox(height: 10),
              Container(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
                decoration: BoxDecoration(
                  color: AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      'PENALTY · COLLECTED SEPARATELY',
                      style: TextStyle(
                        fontSize: 11.5,
                        fontWeight: FontWeight.w800,
                        letterSpacing: 0.3,
                        color: AppColors.danger,
                      ),
                    ),
                    const SizedBox(height: 4),
                    if (k.penaltyAuto > 0)
                      AmountLine(
                        label: 'Penalty (late)',
                        value: inr(k.penaltyAuto),
                        valueColor: AppColors.danger,
                      ),
                    if (k.penaltyAdded > 0)
                      AmountLine(
                        label: 'Penalty added',
                        value: inr(k.penaltyAdded),
                        valueColor: AppColors.danger,
                      ),
                    if (k.penaltyWaived > 0)
                      AmountLine(
                        label: 'Penalty waived',
                        value: '− ${inr(k.penaltyWaived)}',
                        valueColor: AppColors.success,
                      ),
                    if (k.penaltyPaid > 0)
                      AmountLine(
                        label: 'Penalty paid',
                        value: '− ${inr(k.penaltyPaid)}',
                        valueColor: AppColors.success,
                      ),
                    AmountLine(
                      label: 'Penalty left',
                      value: inr(k.penaltyLeft),
                      strong: true,
                    ),
                  ],
                ),
              ),
            ],
            if (loan.status == LoanStatus.active && loan.id != null) ...[
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: () => _change(context, PenaltyAction.add),
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppColors.danger,
                        minimumSize: const Size(0, 44),
                      ),
                      icon: const Icon(Icons.add_rounded, size: 18),
                      label: const Text('Add penalty'),
                    ),
                  ),
                  if (k.penaltyLeft > 0) ...[
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: () => _change(context, PenaltyAction.waive),
                        style: OutlinedButton.styleFrom(
                          foregroundColor: AppColors.success,
                          minimumSize: const Size(0, 44),
                        ),
                        icon: const Icon(Icons.money_off_rounded, size: 18),
                        label: const Text('Waive penalty'),
                      ),
                    ),
                  ],
                ],
              ),
            ],
            if (k.status != KishtStatus.paid &&
                loan.penaltyAmount > 0 &&
                k.penalty == 0)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: InfoNote.warning(
                  text:
                      'If not paid on time, a penalty of ${inr(loan.penaltyAmount)} is added once'
                      '${loan.graceDays > 0 ? ' after ${loan.graceDays} days' : ''}.',
                ),
              ),
          ],
        ),
      ),
    );
  }
}
