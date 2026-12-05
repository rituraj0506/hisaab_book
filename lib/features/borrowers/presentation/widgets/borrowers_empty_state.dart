import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';

/// Space kept free at the bottom for Home's floating bottom bar.
const double _bottomBarSpace = 110;

/// One calm layout for every "nothing to show" case: a quiet icon,
/// a short title, one line of help and at most one action.
class BorrowerStateView extends StatelessWidget {
  const BorrowerStateView({
    super.key,
    required this.icon,
    required this.tint,
    required this.title,
    required this.message,
    this.action,
    this.onRefresh,
  });

  final IconData icon;
  final Color tint;
  final String title;
  final String message;
  final Widget? action;
  final Future<void> Function()? onRefresh;

  @override
  Widget build(BuildContext context) {
    final content = LayoutBuilder(
      builder: (context, box) => SingleChildScrollView(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(32, 0, 32, _bottomBarSpace),
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minHeight: math.max(0, box.maxHeight - _bottomBarSpace),
          ),
          child: Align(
            // Slightly above centre reads as balanced on tall phones.
            alignment: const Alignment(0, -0.2),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 320),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  _IconBadge(icon: icon, tint: tint),
                  const SizedBox(height: 24),
                  Text(
                    title,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 19,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                      color: AppColors.textPrimary,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    message,
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 14,
                      height: 1.5,
                      color: AppColors.textMuted,
                    ),
                  ),
                  if (action != null) ...[const SizedBox(height: 24), action!],
                ],
              ),
            ),
          ),
        ),
      ),
    );
    return onRefresh == null
        ? content
        : RefreshIndicator(onRefresh: onRefresh!, child: content);
  }
}

/// Soft tinted square with two faint rings behind it.
class _IconBadge extends StatelessWidget {
  const _IconBadge({required this.icon, required this.tint});

  final IconData icon;
  final Color tint;

  @override
  Widget build(BuildContext context) {
    Widget ring(double size, double alpha) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: tint.withValues(alpha: alpha)),
      ),
    );

    return SizedBox(
      width: 168,
      height: 168,
      child: Stack(
        alignment: Alignment.center,
        children: [
          ring(168, 0.06),
          ring(124, 0.10),
          Container(
            width: 80,
            height: 80,
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
              border: Border.all(color: tint.withValues(alpha: 0.14)),
              boxShadow: [
                BoxShadow(
                  color: tint.withValues(alpha: 0.12),
                  blurRadius: 24,
                  offset: const Offset(0, 10),
                ),
              ],
            ),
            child: Icon(icon, size: 36, color: tint),
          ),
        ],
      ),
    );
  }
}

/// First run: the lender has no borrowers yet.
class BorrowersEmptyState extends StatelessWidget {
  const BorrowersEmptyState({
    super.key,
    required this.onAdd,
    required this.onRefresh,
  });

  final VoidCallback onAdd;
  final Future<void> Function() onRefresh;

  @override
  Widget build(BuildContext context) {
    return BorrowerStateView(
      icon: Icons.people_outline_rounded,
      tint: AppColors.primary,
      title: 'No borrowers yet',
      message:
          'Add the people you lend to. Their loans, byaj and payments '
          'will appear here.',
      onRefresh: onRefresh,
      action: FilledButton.icon(
        onPressed: onAdd,
        style: FilledButton.styleFrom(
          minimumSize: const Size(0, 48),
          padding: const EdgeInsets.symmetric(horizontal: 24),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(14),
          ),
        ),
        icon: const Icon(Icons.add_rounded, size: 20),
        label: const Text(
          'Add borrower',
          style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
        ),
      ),
    );
  }
}

/// Search found nothing.
class BorrowersNoMatch extends StatelessWidget {
  const BorrowersNoMatch({
    super.key,
    required this.query,
    required this.onClear,
  });

  final String query;
  final VoidCallback onClear;

  @override
  Widget build(BuildContext context) {
    return BorrowerStateView(
      icon: Icons.search_rounded,
      tint: AppColors.textSecondary,
      title: 'No results',
      message: 'No borrower matches "$query". Try a name, mobile or village.',
      action: TextButton(onPressed: onClear, child: const Text('Clear search')),
    );
  }
}

/// Loading failed.
class BorrowersErrorState extends StatelessWidget {
  const BorrowersErrorState({
    super.key,
    required this.message,
    required this.onRetry,
  });

  final String? message;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    return BorrowerStateView(
      icon: Icons.wifi_off_rounded,
      tint: AppColors.danger,
      title: 'Couldn\'t load borrowers',
      message: message ?? 'Something went wrong. Please try again.',
      onRefresh: onRetry,
      action: OutlinedButton(
        onPressed: onRetry,
        style: OutlinedButton.styleFrom(
          minimumSize: const Size(0, 44),
          padding: const EdgeInsets.symmetric(horizontal: 22),
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
        ),
        child: const Text('Try again'),
      ),
    );
  }
}

/// Grey placeholder rows with a soft pulse while the list loads.
class BorrowersSkeleton extends StatefulWidget {
  const BorrowersSkeleton({super.key});

  @override
  State<BorrowersSkeleton> createState() => _BorrowersSkeletonState();
}

class _BorrowersSkeletonState extends State<BorrowersSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse = AnimationController(
    vsync: this,
    duration: const Duration(milliseconds: 900),
  )..repeat(reverse: true);

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    Widget bar(double w, double h, Color c) => Container(
      width: w,
      height: h,
      decoration: BoxDecoration(
        color: c,
        borderRadius: BorderRadius.circular(6),
      ),
    );

    return FadeTransition(
      opacity: Tween(begin: 0.5, end: 1.0).animate(_pulse),
      child: ListView.separated(
        physics: const NeverScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(20, 12, 20, _bottomBarSpace),
        itemCount: 6,
        separatorBuilder: (_, _) => const SizedBox(height: 10),
        itemBuilder: (_, i) => Container(
          height: 76,
          padding: const EdgeInsets.symmetric(horizontal: 16),
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(16),
          ),
          child: Row(
            children: [
              const CircleAvatar(
                radius: 22,
                backgroundColor: Color(0xFFEFF1F6),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    bar(110.0 + (i % 3) * 20, 10, const Color(0xFFEFF1F6)),
                    const SizedBox(height: 8),
                    bar(72, 8, const Color(0xFFF4F5F9)),
                  ],
                ),
              ),
              bar(56, 10, const Color(0xFFEFF1F6)),
            ],
          ),
        ),
      ),
    );
  }
}
