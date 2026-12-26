import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../approvals/presentation/pages/approvals_page.dart';
import '../../../auth/presentation/cubits/auth_cubit.dart';
import '../../../borrowers/presentation/pages/borrower_form_page.dart';
import '../../../collections/data/models/collection_models.dart';
import '../../../collections/presentation/pages/collections_page.dart';
import '../../../employees/presentation/pages/employees_page.dart';
import '../../../loans/data/models/loan_preview.dart';
import '../../../loans/presentation/pages/loan_details_page.dart';
import '../../../reports/presentation/pages/report_pdf_page.dart';
import '../../../reports/presentation/pages/graphs_page.dart';
import '../../data/models/dashboard_summary_model.dart';
import '../cubits/dashboard_cubit.dart';
import '../widgets/account_sheet.dart';
import '../widgets/feature_grid.dart';
import '../widgets/home_header.dart';
import '../widgets/recent_loan_tile.dart';
import '../widgets/summary_banner.dart';
import '../../../loans/presentation/cubits/loans_list_cubit.dart';

/// Home tab: navy header, loan book banner, feature grid, today's collections,
/// this month, latest loans. Every number comes from `GET /dashboard`.
class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.onSwitchTab});

  /// Switches the bottom-bar tab (1 = Borrowers, 2 = Loans, 3 = Reports).
  final ValueChanged<int> onSwitchTab;

  static String _greeting() {
    final h = DateTime.now().hour;
    if (h < 12) return 'Good morning,';
    if (h < 17) return 'Good afternoon,';
    return 'Good evening,';
  }

  /// Opens Collections, then refreshes Home (money may have come in there).
  /// Add a borrower from Home; Home shows the borrower count, so ask again (BUG-17).
  Future<void> _addBorrower(BuildContext context) async {
    final cubit = context.read<DashboardCubit>();
    final saved = await BorrowerFormPage.openAdd(context);
    if (saved != null) cubit.load();
  }

  Future<void> _collections(BuildContext context, CollectionView view) async {
    final cubit = context.read<DashboardCubit>();
    await CollectionsPage.open(context, view);
    cubit.load();
  }

  Future<void> _approvals(BuildContext context) async {
    final cubit = context.read<DashboardCubit>();
    await ApprovalsPage.open(context);
    if (!cubit.isClosed) cubit.load();
  }

  Future<void> _openLoan(BuildContext context, LoanPreview loan) async {
    final cubit = context.read<DashboardCubit>();
    await LoanDetailsPage.open(context, loan);
    cubit.load();
  }

  List<FeatureItem> _features(BuildContext context, DashboardSummaryModel? s) =>
      [
        FeatureItem(
          label: 'Add Borrower',
          icon: Icons.person_add_alt_1_rounded,
          color: const Color(0xFF4338CA),
          onTap: () => _addBorrower(context),
        ),
        FeatureItem(
          label: 'Collect Payment',
          icon: Icons.payments_rounded,
          color: const Color(0xFF059669),
          badge: s?.dueToday.count,
          onTap: () => _collections(context, CollectionView.today),
        ),
        FeatureItem(
          label: 'Borrowers',
          icon: Icons.groups_rounded,
          color: const Color(0xFF0284C7),
          onTap: () => onSwitchTab(1),
        ),
        FeatureItem(
          label: 'Overdue',
          icon: Icons.warning_amber_rounded,
          color: const Color(0xFFDC2626),
          badge: s?.overdue.count,
          onTap: () => _collections(context, CollectionView.overdue),
        ),
        FeatureItem(
          label: 'PDF / Excel',
          icon: Icons.picture_as_pdf_rounded,
          color: const Color(0xFF7C3AED),
          onTap: () => ReportPdfPage.open(context),
        ),
        FeatureItem(
          label: 'Reports',
          icon: Icons.insights_rounded,
          color: const Color(0xFF0D9488),
          onTap: () => onSwitchTab(3), // Reports
        ),
        FeatureItem(
          label: 'Graphs',
          icon: Icons.pie_chart_rounded,
          color: const Color(0xFF2563EB),
          onTap: () => GraphsPage.open(context),
        ),
        FeatureItem(
          label: 'Employees',
          icon: Icons.badge_rounded,
          color: const Color(0xFFB45309),
          onTap: () => EmployeesPage.open(context),
        ),
        FeatureItem(
          label: 'Approvals',
          icon: Icons.fact_check_rounded,
          color: const Color(0xFFBE185D),
          badge: s?.collectionsWaiting.count,
          onTap: () => _approvals(context),
        ),
      ];

  @override
  Widget build(BuildContext context) {
    final name = context.select<AuthCubit, String>(
      (c) => c.state.user?.displayName ?? 'Lender',
    );
    final top = MediaQuery.paddingOf(context).top;

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: BlocBuilder<DashboardCubit, DashboardState>(
        builder: (context, state) {
          final summary = state.summary;
          return RefreshIndicator(
            onRefresh: context.read<DashboardCubit>().load,
            edgeOffset: top,
            child: ListView(
              padding: const EdgeInsets.only(bottom: 120),
              children: [
                Stack(
                  children: [
                    Positioned(
                      top: 0,
                      left: 0,
                      right: 0,
                      height: top + 220,
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppColors.navy,
                          borderRadius: BorderRadius.vertical(
                            bottom: Radius.circular(28),
                          ),
                        ),
                      ),
                    ),
                    Padding(
                      padding: EdgeInsets.fromLTRB(20, top + 12, 20, 0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          HomeHeader(
                            greeting: _greeting(),
                            name: name,
                            onAddBorrower: () => _addBorrower(context),
                            onAccount: () => AccountSheet.show(context),
                          ),
                          const SizedBox(height: 18),
                          if (summary != null)
                            SummaryBanner(summary: summary)
                          else
                            _BannerPlaceholder(
                              failed: state.status == DashboardStatus.failure,
                              message: state.errorMessage,
                              onRetry: context.read<DashboardCubit>().load,
                            ),
                        ],
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      FeatureGrid(items: _features(context, summary)),
                      if (summary != null) ...[
                        const SizedBox(height: 22),
                        _SectionTitle(
                          'Collections',
                          action: 'Open',
                          onAction: () =>
                              _collections(context, CollectionView.today),
                        ),
                        _CollectionStrip(
                          summary: summary,
                          onOpen: (v) => _collections(context, v),
                        ),
                        if (summary.numberPending > 0) ...[
                          const SizedBox(height: 12),
                          _NumberPendingBanner(
                            count: summary.numberPending,
                            onTap: () {
                              context.read<LoansListCubit>().selectNumberPending();
                              onSwitchTab(2); // Loans
                            },
                          ),
                        ],
                        const SizedBox(height: 22),
                        const _SectionTitle('This month'),
                        _MonthStats(summary: summary),
                        const SizedBox(height: 22),
                        _SectionTitle(
                          'Recent loans',
                          action: 'View all',
                          onAction: () => onSwitchTab(2), // Loans
                        ),
                        _RecentLoans(
                          loans: summary.recentLoans,
                          onOpen: (l) => _openLoan(context, l),
                        ),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );
  }
}

class _BannerPlaceholder extends StatelessWidget {
  const _BannerPlaceholder({
    required this.failed,
    required this.message,
    required this.onRetry,
  });

  final bool failed;
  final String? message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 170,
      decoration: BoxDecoration(
        color: const Color(0xFFF1F0FF),
        borderRadius: BorderRadius.circular(22),
      ),
      alignment: Alignment.center,
      child: failed
          ? Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(
                  Icons.cloud_off_rounded,
                  color: AppColors.textMuted,
                  size: 32,
                ),
                const SizedBox(height: 8),
                Text(
                  message ?? 'Could not load',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: AppColors.textSecondary),
                ),
                TextButton(onPressed: onRetry, child: const Text('Retry')),
              ],
            )
          : const CircularProgressIndicator(),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle(this.title, {this.action, this.onAction});

  final String title;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 40,
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
            ),
          ),
          if (action != null)
            TextButton(onPressed: onAction, child: Text(action!)),
        ],
      ),
    );
  }
}

/// Due today / late, each opens that Collections list. ("Next 7 days" and the
/// "Due This Week" tile were removed, owner 11 Dec 2026: Collect payment has Range.)
class _CollectionStrip extends StatelessWidget {
  const _CollectionStrip({required this.summary, required this.onOpen});

  final DashboardSummaryModel summary;
  final ValueChanged<CollectionView> onOpen;

  @override
  Widget build(BuildContext context) {
    final tiles = [
      (
        CollectionView.today,
        'Due today',
        summary.dueToday,
        AppColors.byaj,
        AppColors.byajSoft,
      ),
      (
        CollectionView.overdue,
        'Late',
        summary.overdue,
        AppColors.danger,
        AppColors.dangerSoft,
      ),
    ];
    final collected = summary.collectedToday;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D0F172A),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              for (final (i, (view, label, total, color, soft))
                  in tiles.indexed) ...[
                if (i > 0) const SizedBox(width: 8),
                Expanded(
                  child: Material(
                    color: soft,
                    borderRadius: BorderRadius.circular(14),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(14),
                      onTap: () => onOpen(view),
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(10, 9, 8, 9),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              label,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: 12.5,
                                fontWeight: FontWeight.w700,
                                color: color,
                              ),
                            ),
                            const SizedBox(height: 2),
                            FittedBox(
                              fit: BoxFit.scaleDown,
                              alignment: Alignment.centerLeft,
                              child: Text(
                                AppTheme.rupees(total.amount),
                                style: const TextStyle(
                                  fontSize: 16,
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ),
                            Text(
                              '${total.count} ${total.count == 1 ? 'loan' : 'loans'}',
                              style: const TextStyle(
                                fontSize: 11.5,
                                color: AppColors.textMuted,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              ],
            ],
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              const Icon(
                Icons.savings_rounded,
                size: 18,
                color: AppColors.success,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  collected.count == 0
                      ? 'Nothing collected yet today'
                      : 'Collected today ${AppTheme.rupees(collected.amount)} · '
                            '${collected.count} ${collected.count == 1 ? 'payment' : 'payments'}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w600,
                    color: AppColors.success,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

/// Money in, money given, borrowers.
class _MonthStats extends StatelessWidget {
  const _MonthStats({required this.summary});

  final DashboardSummaryModel summary;

  @override
  Widget build(BuildContext context) {
    String loans(int n) => '$n ${n == 1 ? 'loan' : 'loans'}';
    final stats = [
      (
        Icons.south_west_rounded,
        AppColors.success,
        'Collected',
        AppTheme.rupees(summary.collectedThisMonth.amount),
        '${summary.collectedThisMonth.count} ${summary.collectedThisMonth.count == 1 ? 'payment' : 'payments'}',
      ),
      (
        Icons.north_east_rounded,
        AppColors.primary,
        'Given',
        AppTheme.rupees(summary.givenThisMonth.amount),
        loans(summary.givenThisMonth.count),
      ),
      (
        Icons.groups_rounded,
        const Color(0xFF0284C7),
        'Borrowers',
        '${summary.borrowers}',
        '${summary.borrowersWithLoans} with loans',
      ),
    ];
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          for (final (i, (icon, color, label, value, sub))
              in stats.indexed) ...[
            if (i > 0) const SizedBox(width: 8),
            Expanded(
              child: Container(
                padding: const EdgeInsets.fromLTRB(10, 10, 8, 10),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: const Color(0xFFEDEFF5)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Icon(icon, size: 16, color: color),
                        const SizedBox(width: 4),
                        Expanded(
                          child: Text(
                            label,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              color: AppColors.textSecondary,
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(
                        value,
                        style: const TextStyle(
                          fontSize: 16,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                    Text(
                      sub,
                      maxLines: 2,
                      style: const TextStyle(
                        fontSize: 11.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _RecentLoans extends StatelessWidget {
  const _RecentLoans({required this.loans, required this.onOpen});

  final List<LoanPreview> loans;
  final ValueChanged<LoanPreview> onOpen;

  @override
  Widget build(BuildContext context) {
    if (loans.isEmpty) {
      return Container(
        padding: const EdgeInsets.all(24),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
        ),
        child: const Text(
          'No loans yet. Tap + below to give the first one.',
          textAlign: TextAlign.center,
          style: TextStyle(color: AppColors.textMuted),
        ),
      );
    }
    return Container(
      clipBehavior: Clip.antiAlias,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0D0F172A),
            blurRadius: 16,
            offset: Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          for (var i = 0; i < loans.length; i++) ...[
            if (i > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            RecentLoanTile(loan: loans[i], onTap: () => onOpen(loans[i])),
          ],
        ],
      ),
    );
  }
}

/// "3 vehicle numbers pending": vehicle loans whose number has not come yet
/// (it often comes 1–2 months after the loan). Opens the Loans tab filtered.
class _NumberPendingBanner extends StatelessWidget {
  const _NumberPendingBanner({required this.count, required this.onTap});

  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.byajSoft,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 10, 12),
          child: Row(
            children: [
              const Icon(Icons.pending_actions_rounded, color: AppColors.byaj),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  count == 1
                      ? '1 vehicle number pending'
                      : '$count vehicle numbers pending',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.byaj,
                  ),
                ),
              ),
              const Text('Add', style: TextStyle(fontWeight: FontWeight.w700, color: AppColors.byaj)),
              const Icon(Icons.chevron_right_rounded, color: AppColors.byaj),
            ],
          ),
        ),
      ),
    );
  }
}
