import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/loan_preview.dart';
import 'loan_form_widgets.dart' show inr;

/// Shown under "First EMI on" when the chosen date is later than usual and
/// the choice changes the EMI (client requirement, 16 Dec 2026):
/// grace (EMI as usual) or interest for the extra days.
class FirstDueGraceChoice extends StatelessWidget {
  const FirstDueGraceChoice({
    super.key,
    required this.choice,
    required this.count,
    required this.grace,
    required this.onChanged,
  });

  final FirstDueChoice choice;

  /// Number of EMIs, for "₹1,333.33 × 12".
  final int count;
  final bool grace;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    final days = choice.lateDays == 1 ? '1 day' : '${choice.lateDays} days';
    return Container(
      key: const Key('first-due-grace-choice'),
      margin: const EdgeInsets.only(top: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 12, 6),
      decoration: BoxDecoration(
        color: AppColors.byajSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              const Icon(
                Icons.event_busy_rounded,
                color: AppColors.byaj,
                size: 20,
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  'First EMI is $days later than usual',
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textPrimary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          _Option(
            key: const Key('grace-keep-emi'),
            selected: grace,
            title: 'Grace period — keep EMI the same',
            amount: '${inr(choice.withGraceEmi)} × $count',
            onTap: () => onChanged(true),
          ),
          _Option(
            key: const Key('grace-charge-interest'),
            selected: !grace,
            title: 'Charge interest for the extra days',
            amount: '${inr(choice.withoutGraceEmi)} × $count',
            onTap: () => onChanged(false),
          ),
        ],
      ),
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({
    super.key,
    required this.selected,
    required this.title,
    required this.amount,
    required this.onTap,
  });

  final bool selected;
  final String title;
  final String amount;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      inMutuallyExclusiveGroup: true,
      button: true,
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Row(
            children: [
              Icon(
                selected
                    ? Icons.radio_button_checked_rounded
                    : Icons.radio_button_unchecked_rounded,
                color: selected ? AppColors.primary : AppColors.textMuted,
                size: 22,
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      style: TextStyle(
                        fontSize: 14,
                        fontWeight: selected
                            ? FontWeight.w700
                            : FontWeight.w500,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      amount,
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.textSecondary,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
