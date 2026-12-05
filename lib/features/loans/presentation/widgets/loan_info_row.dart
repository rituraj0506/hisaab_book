import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// A label/value row, or a stacked label over a bold value.
class LoanInfoRow extends StatelessWidget {
  const LoanInfoRow(
    this.label,
    this.value, {
    super.key,
    this.last = false,
    this.valueColor,
  }) : _stacked = false;

  const LoanInfoRow.stacked(
    this.label,
    this.value, {
    super.key,
    this.valueColor,
  }) : _stacked = true,
       last = true;

  final String label;
  final String value;
  final bool last;
  final Color? valueColor;
  final bool _stacked;

  @override
  Widget build(BuildContext context) {
    if (_stacked) {
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: TextStyle(
              fontSize: 17,
              fontWeight: FontWeight.w700,
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 11),
      decoration: BoxDecoration(
        border: last
            ? null
            : const Border(bottom: BorderSide(color: AppColors.divider)),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              label,
              style: const TextStyle(fontSize: 14, color: AppColors.textMuted),
            ),
          ),
          Text(
            value,
            style: TextStyle(
              fontSize: 14,
              fontWeight: FontWeight.w600,
              color: valueColor ?? AppColors.textPrimary,
            ),
          ),
        ],
      ),
    );
  }
}
