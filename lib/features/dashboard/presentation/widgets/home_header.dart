import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// Top bar on the navy background: logo pill on the left, round icon buttons on the right.
class HomeHeader extends StatelessWidget {
  const HomeHeader({
    super.key,
    required this.greeting,
    required this.name,
    required this.onAddBorrower,
    required this.onAccount,
  });

  final String greeting;
  final String name;
  final VoidCallback onAddBorrower;
  final VoidCallback onAccount;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            // Logo takes the room it needs; the buttons stay on the right.
            Expanded(
              child: Align(
                alignment: Alignment.centerLeft,
                child: Container(
                  height: 44,
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Container(
                        width: 26,
                        height: 26,
                        decoration: BoxDecoration(
                          color: AppColors.primary,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: const Icon(
                          Icons.currency_rupee_rounded,
                          color: Colors.white,
                          size: 16,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Flexible(
                        child: Text(
                          'HisabBook',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            fontSize: 16,
                            fontWeight: FontWeight.w800,
                            color: AppColors.navy,
                            letterSpacing: -0.3,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            _RoundIconButton(
              icon: Icons.person_add_alt_1_rounded,
              tooltip: 'Add borrower',
              onTap: onAddBorrower,
            ),
            const SizedBox(width: 10),
            _RoundIconButton(
              icon: Icons.person_outline_rounded,
              tooltip: 'Account',
              onTap: onAccount,
              square: true,
            ),
          ],
        ),
        const SizedBox(height: 18),
        Text(
          greeting,
          style: const TextStyle(fontSize: 14, color: AppColors.onNavyMuted),
        ),
        const SizedBox(height: 2),
        Text(
          name,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            fontSize: 22,
            fontWeight: FontWeight.w800,
            color: Colors.white,
            letterSpacing: -0.3,
          ),
        ),
      ],
    );
  }
}

class _RoundIconButton extends StatelessWidget {
  const _RoundIconButton({
    required this.icon,
    required this.tooltip,
    required this.onTap,
    this.square = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback onTap;
  final bool square;

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(square ? 12 : 22);
    return Tooltip(
      message: tooltip,
      child: Material(
        color: Colors.white,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: SizedBox(
            width: 44,
            height: 44,
            child: Icon(icon, color: AppColors.navy, size: 22),
          ),
        ),
      ),
    );
  }
}
