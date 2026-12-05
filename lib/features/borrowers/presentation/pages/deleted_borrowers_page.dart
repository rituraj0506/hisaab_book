import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/borrower_model.dart';
import '../cubits/borrowers_cubit.dart';
import '../cubits/deleted_borrowers_cubit.dart';
import '../widgets/borrowers_empty_state.dart';

/// Borrowers deleted after their loans were closed, with Restore.
class DeletedBorrowersPage extends StatelessWidget {
  const DeletedBorrowersPage({super.key});

  /// Opens the page; anyone restored there is put back in the Borrowers list.
  static Future<void> open(BuildContext context) async {
    final list = context.read<BorrowersCubit>();
    final restored = await Navigator.of(
      context,
    ).pushNamed(AppRoutes.deletedBorrowers) as List<BorrowerModel>?;
    for (final b in restored ?? const <BorrowerModel>[]) {
      list.added(b);
    }
  }

  Future<void> _restore(BuildContext context, BorrowerModel b) async {
    final messenger = ScaffoldMessenger.of(context);
    final cubit = context.read<DeletedBorrowersCubit>();
    final restored = await cubit.restore(b.id);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            restored != null
                ? '${b.name} is back in your borrowers'
                : (cubit.state.errorMessage ?? 'Could not restore ${b.name}'),
          ),
          backgroundColor: restored != null
              ? AppColors.success
              : AppColors.danger,
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DeletedBorrowersCubit, DeletedBorrowersState>(
      builder: (context, state) {
        final cubit = context.read<DeletedBorrowersCubit>();
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) Navigator.of(context).pop(state.restored);
          },
          child: Scaffold(
            backgroundColor: AppColors.background,
            body: Column(
              children: [
                _Header(count: state.items.length),
                Expanded(
                  child: switch (state.status) {
                    DeletedBorrowersStatus.loading => const BorrowersSkeleton(),
                    DeletedBorrowersStatus.failure => BorrowersErrorState(
                      message: state.errorMessage,
                      onRetry: cubit.load,
                    ),
                    DeletedBorrowersStatus.success when state.items.isEmpty =>
                      BorrowerStateView(
                        icon: Icons.delete_outline_rounded,
                        tint: AppColors.textSecondary,
                        title: 'No deleted borrowers',
                        message:
                            'Borrowers you delete after their loans are '
                            'closed will appear here, ready to restore.',
                        onRefresh: cubit.load,
                      ),
                    DeletedBorrowersStatus.success => RefreshIndicator(
                      onRefresh: cubit.load,
                      child: ListView(
                        padding: const EdgeInsets.fromLTRB(20, 4, 20, 32),
                        children: [
                          const _Note(),
                          const SizedBox(height: 12),
                          for (final b in state.items) ...[
                            _DeletedTile(
                              borrower: b,
                              restoring: state.restoringIds.contains(b.id),
                              onRestore: () => _restore(context, b),
                            ),
                            const SizedBox(height: 10),
                          ],
                        ],
                      ),
                    ),
                  },
                ),
              ],
            ),
          ),
        );
      },
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Container(
      color: AppColors.surface,
      padding: EdgeInsets.fromLTRB(
        8,
        MediaQuery.paddingOf(context).top + 8,
        20,
        14,
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Back',
            onPressed: () => Navigator.maybePop(context),
            icon: const Icon(Icons.arrow_back_rounded),
          ),
          const SizedBox(width: 4),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Deleted borrowers',
                  style: TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                  ),
                ),
                if (count > 0)
                  Text(
                    '$count can be restored',
                    style: const TextStyle(
                      fontSize: 13,
                      color: AppColors.textMuted,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _Note extends StatelessWidget {
  const _Note();

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primarySoft.withValues(alpha: 0.6),
        borderRadius: BorderRadius.circular(14),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.info_outline_rounded, size: 18, color: AppColors.primary),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'Their old loans are safe. Restore someone to see their '
              'history again or give them a new loan.',
              style: TextStyle(
                fontSize: 12.5,
                height: 1.45,
                color: AppColors.textSecondary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _DeletedTile extends StatelessWidget {
  const _DeletedTile({
    required this.borrower,
    required this.restoring,
    required this.onRestore,
  });

  final BorrowerModel borrower;
  final bool restoring;
  final VoidCallback onRestore;

  @override
  Widget build(BuildContext context) {
    final b = borrower;
    final details = [
      if (b.deletedAt != null) 'Deleted ${AppTheme.date(b.deletedAt!)}',
      if (b.pastLoans > 0)
        '${b.pastLoans} old ${b.pastLoans == 1 ? 'loan' : 'loans'}',
    ].join('\n'); // one fact per line so nothing gets cut off

    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Row(
        children: [
          CircleAvatar(
            radius: 22,
            backgroundColor: const Color(0xFFEFF1F6),
            child: Text(
              AppTheme.initials(b.name),
              style: const TextStyle(
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  b.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  details.isEmpty ? '+91 ${b.mobile}' : details,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            height: 38,
            child: OutlinedButton(
              onPressed: restoring ? null : onRestore,
              style: OutlinedButton.styleFrom(
                // The theme makes outlined buttons full width; not in a row.
                minimumSize: const Size(0, 38),
                padding: const EdgeInsets.symmetric(horizontal: 14),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
              child: restoring
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Restore'),
            ),
          ),
        ],
      ),
    );
  }
}
