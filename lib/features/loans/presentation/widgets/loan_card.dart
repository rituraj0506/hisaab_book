import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/loan_draft.dart';
import '../../data/models/loan_preview.dart';
import 'loan_form_widgets.dart';

/// "EMI" ("EMIs") on EMI loans, "Payment" ("Payments") on one-time loans —
/// the word for one scheduled payment (owner, 11 Dec 2026: no "kisht" in the app).
String emiWord(LoanPreview l, {bool plural = false}) => l.kind == LoanKind.oneTime
    ? (plural ? 'Payments' : 'Payment')
    : (plural ? 'EMIs' : 'EMI');

/// "EMI · monthly", "One-time", "Byaj".
String loanKindLabel(LoanPreview l) => switch (l.kind) {
  LoanKind.emi => switch (l.frequency) {
    Frequency.daily => 'Daily EMI',
    Frequency.weekly => 'Weekly EMI',
    _ => 'Monthly EMI',
  },
  LoanKind.oneTime => 'One-time',
  LoanKind.byaj => 'Byaj',
};

/// "3 Jan"
String shortDate(DateTime d) => AppTheme.date(d).split(' ').take(2).join(' ');

/// One line about where the loan stands, with a colour.
class LoanStanding {
  const LoanStanding(this.text, this.color, this.background, this.icon);

  final String text;
  final Color color;
  final Color background;
  final IconData icon;

  static LoanStanding of(LoanPreview l) {
    if (l.status == LoanStatus.cancelled) {
      return LoanStanding(
        (l.cancelReason ?? '').isEmpty
            ? 'Cancelled'
            : 'Cancelled · ${l.cancelReason}',
        AppColors.textSecondary,
        AppColors.surfaceMuted,
        Icons.block_rounded,
      );
    }
    if (l.status == LoanStatus.closed) {
      return const LoanStanding(
        'Closed',
        AppColors.success,
        AppColors.successSoft,
        Icons.check_circle_rounded,
      );
    }
    if (l.onlyPenaltyLeft) {
      // Every kisht paid; the loan stays open for its penalty (owner, 6 Dec 2026).
      return LoanStanding(
        'Only penalty ${inr(l.penaltyLeft)} left',
        AppColors.danger,
        AppColors.dangerSoft,
        Icons.gavel_rounded,
      );
    }
    if (l.isOverdue) {
      final what = l.kind == LoanKind.byaj
          ? '${l.overdueCount} ${l.overdueCount == 1 ? 'month' : 'months'} byaj late'
          : '${l.overdueCount} ${emiWord(l, plural: l.overdueCount != 1)} late';
      return LoanStanding(
        '$what · ${inr(l.overdueAmount)} · ${l.daysOverdue} ${l.daysOverdue == 1 ? 'day' : 'days'}',
        AppColors.danger,
        AppColors.dangerSoft,
        Icons.error_rounded,
      );
    }
    final next = l.nextDue;
    if (next == null) {
      return const LoanStanding(
        'Nothing due',
        AppColors.textSecondary,
        AppColors.surfaceMuted,
        Icons.schedule_rounded,
      );
    }
    if (l.dueToday) {
      return LoanStanding(
        'Due today · ${inr(next.amount)}',
        AppColors.byaj,
        AppColors.byajSoft,
        Icons.today_rounded,
      );
    }
    return LoanStanding(
      'Next ${inr(next.amount)} on ${shortDate(next.dueOn)}',
      AppColors.primary,
      AppColors.primarySoft,
      Icons.event_rounded,
    );
  }
}

/// A loan in the Loans list or on a borrower's profile.
class LoanCard extends StatelessWidget {
  const LoanCard({
    super.key,
    required this.loan,
    required this.onTap,
    this.showBorrower = true,
  });

  final LoanPreview loan;
  final VoidCallback onTap;

  /// Off on the borrower's own profile.
  final bool showBorrower;

  @override
  Widget build(BuildContext context) {
    final l = loan;
    final standing = LoanStanding.of(l);
    final name = l.borrowerName ?? 'Borrower';
    final title = showBorrower ? name : (l.loanNumber ?? 'Loan');
    final subtitle = [
      if (showBorrower) ?l.loanNumber,
      loanKindLabel(l),
      if (!showBorrower) 'Given ${shortDate(l.givenOn)}',
    ].join(' · ');

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEDEFF5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  if (showBorrower) ...[
                    CircleAvatar(
                      radius: 21,
                      backgroundColor: AppColors.primarySoft,
                      child: Text(
                        AppTheme.initials(name),
                        style: const TextStyle(
                          fontWeight: FontWeight.w700,
                          color: AppColors.primary,
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                  ],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          title,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          subtitle,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 12.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                        // "E-rickshaw · UP 32 AB 1234" or "E-rickshaw · Number pending · 38 days".
                        if (l.purposeLine != null)
                          Text(
                            l.numberPending
                                ? [?l.purposeLabel, l.numberPendingText].join(' · ')
                                : l.purposeLine!,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 12.5,
                              fontWeight: FontWeight.w600,
                              color: l.numberPending
                                  ? AppColors.byaj
                                  : AppColors.textSecondary,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        inr(l.totalOutstanding),
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'to collect',
                        style: TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 12),
              RepaidBar(percent: l.percentRepaid),
              const SizedBox(height: 10),
              StandingChip(standing: standing),
            ],
          ),
        ),
      ),
    );
  }
}

/// Thin progress bar with "N% repaid".
class RepaidBar extends StatelessWidget {
  const RepaidBar({super.key, required this.percent, this.light = false});

  final int percent;

  /// White text for the navy header.
  final bool light;

  @override
  Widget build(BuildContext context) {
    final p = percent.clamp(0, 100) / 100;
    return Row(
      children: [
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: p,
              minHeight: 6,
              backgroundColor: light
                  ? Colors.white.withValues(alpha: 0.18)
                  : const Color(0xFFEDEFF5),
              color: light ? Colors.white : AppColors.success,
            ),
          ),
        ),
        const SizedBox(width: 10),
        Text(
          '$percent% repaid',
          style: TextStyle(
            fontSize: 12,
            fontWeight: FontWeight.w600,
            color: light ? AppColors.onNavyMuted : AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class StandingChip extends StatelessWidget {
  const StandingChip({super.key, required this.standing});

  final LoanStanding standing;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
      decoration: BoxDecoration(
        color: standing.background,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Row(
        children: [
          Icon(standing.icon, size: 15, color: standing.color),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              standing.text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w700,
                color: standing.color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
