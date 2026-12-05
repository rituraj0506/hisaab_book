import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/borrower_model.dart';

class BorrowerTile extends StatelessWidget {
  const BorrowerTile({super.key, required this.borrower, this.onTap});

  final BorrowerModel borrower;
  final VoidCallback? onTap;

  static const _avatarColors = [
    (AppColors.primarySoft, AppColors.primary),
    (AppColors.successSoft, AppColors.success),
    (AppColors.byajSoft, AppColors.byaj),
    (Color(0xFFFCE7F3), Color(0xFF9D174D)),
    (Color(0xFFE0F2FE), Color(0xFF0369A1)),
  ];

  (String, Color, Color) get _badge => switch (borrower.status) {
    BorrowerStatus.active => (
      'Active',
      AppColors.successSoft,
      AppColors.success,
    ),
    BorrowerStatus.byajDue => ('Byaj due', AppColors.byajSoft, AppColors.byaj),
    BorrowerStatus.overdue => (
      'Overdue',
      AppColors.dangerSoft,
      AppColors.danger,
    ),
    BorrowerStatus.closed => (
      'Closed',
      AppColors.surfaceMuted,
      AppColors.textSecondary,
    ),
    BorrowerStatus.noLoan => ('New', AppColors.primarySoft, AppColors.primary),
  };

  String get _subtitle {
    final place = borrower.village.isEmpty
        ? '+91 ${borrower.mobile}'
        : borrower.village;
    if (borrower.status == BorrowerStatus.closed) return 'Settled · $place';
    if (borrower.status == BorrowerStatus.noLoan) return 'No loan yet · $place';
    final loans = borrower.loanCount == 1 ? 'loan' : 'loans';
    return '${borrower.loanCount} $loans · $place';
  }

  @override
  Widget build(BuildContext context) {
    final colors =
        _avatarColors[borrower.name.hashCode.abs() % _avatarColors.length];
    final (label, badgeBg, badgeFg) = _badge;

    return Card(
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 23,
                backgroundColor: colors.$1,
                child: Text(
                  AppTheme.initials(borrower.name),
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: colors.$2,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      borrower.name,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    const SizedBox(height: 3),
                    Text(
                      _subtitle,
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    AppTheme.rupees(borrower.outstanding),
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 5),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: badgeBg,
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      label,
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: badgeFg,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}
