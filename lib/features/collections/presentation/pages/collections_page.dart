import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../loans/data/models/loan_draft.dart';
import '../../../loans/presentation/pages/loan_details_page.dart';
import '../../../loans/presentation/widgets/loan_card.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../../documents/receipt_sheet.dart';
import '../../../payments/presentation/widgets/collect_payment_sheet.dart';
import '../../data/models/collection_models.dart';
import '../cubits/collections_cubit.dart';

/// Who to collect from: due today, late, coming up. Collect straight from the list.
class CollectionsPage extends StatefulWidget {
  const CollectionsPage({super.key});

  /// Opens the screen on [view].
  static Future<void> open(
    BuildContext context, [
    CollectionView view = CollectionView.today,
  ]) => Navigator.of(context).pushNamed(AppRoutes.collections, arguments: view);

  static const dayChoices = [3, 7, 15, 30];

  @override
  State<CollectionsPage> createState() => _CollectionsPageState();
}

class _CollectionsPageState extends State<CollectionsPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _collect(CollectionItem item) async {
    final cubit = context.read<CollectionsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    // Late + due today (+ charges); with nothing pending, the next kisht / byaj.
    final suggested = item.collectNow > 0
        ? item.collectNow
        : item.loan.nextDue?.amount;
    final result = await CollectPaymentSheet.show(
      context,
      item.loan,
      initialAmount: suggested,
    );
    if (result == null) return;
    cubit.load();
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: AppColors.success,
          content: Text(
            paymentResultText(
              result,
              from: item.loan.borrowerName ?? 'borrower',
            ),
          ),
          duration: const Duration(seconds: 8),
          persist: false, // goes away by itself even with the Receipt button
          action: SnackBarAction(
            label: 'Receipt',
            textColor: Colors.white,
            onPressed: () => ReceiptSheet.show(
              context,
              payment: result.payment,
              loan: result.loan,
            ),
          ),
        ),
      );
  }

  Future<void> _open(CollectionItem item) async {
    final cubit = context.read<CollectionsCubit>();
    await LoanDetailsPage.open(context, item.loan);
    cubit.load(); // a payment, penalty or settle may have happened there
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<CollectionsCubit, CollectionsState>(
      builder: (context, state) {
        final cubit = context.read<CollectionsCubit>();
        final summary = state.data?.summary;
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            title: const Text(
              'Collections',
              style: TextStyle(fontWeight: FontWeight.w800),
            ),
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
            bottom: summary == null
                ? null
                : PreferredSize(
                    preferredSize: const Size.fromHeight(34),
                    child: _CollectedToday(total: summary.collectedToday),
                  ),
          ),
          body: Column(
            children: [
              Container(
                color: AppColors.surface,
                padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        for (final (i, v) in CollectionView.values.indexed) ...[
                          if (i > 0) const SizedBox(width: 8),
                          Expanded(
                            child: _ViewTile(
                              view: v,
                              total: summary?.of(v),
                              days: state.days,
                              selected: state.view == v,
                              onTap: () => cubit.selectView(v),
                            ),
                          ),
                        ],
                      ],
                    ),
                    if (state.view == CollectionView.upcoming) ...[
                      const SizedBox(height: 10),
                      Wrap(
                        spacing: 8,
                        children: [
                          for (final d in CollectionsPage.dayChoices)
                            ChoiceChip(
                              label: Text('$d days'),
                              selected: state.days == d,
                              onSelected: (_) => cubit.setDays(d),
                            ),
                        ],
                      ),
                    ],
                    const SizedBox(height: 10),
                    TextField(
                      controller: _search,
                      onChanged: cubit.search,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Name, mobile or loan no.',
                        prefixIcon: const Icon(Icons.search_rounded),
                        isDense: true,
                        suffixIcon: ValueListenableBuilder<TextEditingValue>(
                          valueListenable: _search,
                          builder: (_, v, _) => v.text.isEmpty
                              ? const SizedBox.shrink()
                              : IconButton(
                                  tooltip: 'Clear search',
                                  icon: const Icon(Icons.close_rounded),
                                  onPressed: () {
                                    _search.clear();
                                    cubit.search('');
                                  },
                                ),
                        ),
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(child: _body(context, state, cubit)),
            ],
          ),
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    CollectionsState state,
    CollectionsCubit cubit,
  ) {
    final items = state.items;
    if (state.status == CollectionsStatus.failure) {
      return BorrowersErrorState(
        message: state.errorMessage,
        onRetry: cubit.load,
      );
    }
    if (state.status == CollectionsStatus.loading && items.isEmpty) {
      return const BorrowersSkeleton();
    }
    if (items.isEmpty) {
      final searching = state.search.isNotEmpty;
      return BorrowerStateView(
        icon: searching ? Icons.search_off_rounded : Icons.task_alt_rounded,
        tint: searching ? AppColors.textSecondary : AppColors.success,
        title: searching
            ? 'No one matches "${state.search}"'
            : switch (state.view) {
                CollectionView.today => 'Nothing due today',
                CollectionView.overdue => 'No one is late',
                CollectionView.upcoming =>
                  'Nothing due in the next ${state.days} days',
              },
        message: searching
            ? 'Try a part of the name, the mobile number or the loan number.'
            : switch (state.view) {
                CollectionView.today =>
                  'Kishte and byaj due today will show here.',
                CollectionView.overdue => 'Every open loan is paid up to date.',
                CollectionView.upcoming => 'Try a longer time.',
              },
        onRefresh: cubit.load,
      );
    }
    final total = state.data?.total ?? items.length;
    return RefreshIndicator(
      onRefresh: cubit.load,
      // Next page when the list is scrolled near its end.
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) {
            cubit.loadMore();
          }
          return false;
        },
        child: ListView.separated(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
          itemCount: items.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 10),
          itemBuilder: (context, i) {
            if (i == items.length) {
              if (state.hasMore && state.moreFailed) {
                return Center(
                  child: TextButton.icon(
                    onPressed: cubit.retryMore,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('Could not load more · Try again'),
                  ),
                );
              }
              // The end of the list is on screen: fetch the next page even without a scroll.
              if (state.hasMore) {
                WidgetsBinding.instance.addPostFrameCallback(
                  (_) => cubit.loadMore(),
                );
              }
              return state.hasMore
                  ? const Padding(
                      padding: EdgeInsets.all(16),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  : Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        total == 1 ? '1 loan' : 'All $total loans shown',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    );
            }
            return CollectionCard(
              item: items[i],
              view: state.view,
              onTap: () => _open(items[i]),
              onCollect: () => _collect(items[i]),
            );
          },
        ),
      ),
    );
  }
}

class _CollectedToday extends StatelessWidget {
  const _CollectedToday({required this.total});

  final CollectionTotal total;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      child: Row(
        children: [
          const Icon(Icons.savings_rounded, size: 18, color: AppColors.success),
          const SizedBox(width: 6),
          Expanded(
            child: Text(
              total.count == 0
                  ? 'Nothing collected yet today'
                  : 'Collected today ${inr(total.amount)} · ${total.count} '
                        '${total.count == 1 ? 'payment' : 'payments'}',
              style: const TextStyle(
                fontWeight: FontWeight.w600,
                color: AppColors.success,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ViewTile extends StatelessWidget {
  const _ViewTile({
    required this.view,
    required this.total,
    required this.days,
    required this.selected,
    required this.onTap,
  });

  final CollectionView view;
  final CollectionTotal? total;
  final int days;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final (label, color, soft) = switch (view) {
      CollectionView.today => ('Today', AppColors.byaj, AppColors.byajSoft),
      CollectionView.overdue => (
        'Late',
        AppColors.danger,
        AppColors.dangerSoft,
      ),
      CollectionView.upcoming => (
        'Next $days days',
        AppColors.primary,
        AppColors.primarySoft,
      ),
    };
    final radius = BorderRadius.circular(14);
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? soft : AppColors.background,
        borderRadius: radius,
        child: InkWell(
          borderRadius: radius,
          onTap: onTap,
          child: Container(
            padding: const EdgeInsets.fromLTRB(10, 8, 8, 8),
            decoration: BoxDecoration(
              borderRadius: radius,
              border: Border.all(
                color: selected ? color : Colors.transparent,
                width: 1.5,
              ),
            ),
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
                    total == null ? '—' : AppTheme.rupees(total!.amount),
                    style: const TextStyle(
                      fontSize: 16,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                ),
                Text(
                  total == null
                      ? ' '
                      : '${total!.count} ${total!.count == 1 ? 'loan' : 'loans'}',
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
    );
  }
}

/// One loan to collect from.
class CollectionCard extends StatelessWidget {
  const CollectionCard({
    super.key,
    required this.item,
    required this.view,
    required this.onTap,
    required this.onCollect,
  });

  final CollectionItem item;
  final CollectionView view;
  final VoidCallback onTap;
  final VoidCallback onCollect;

  String _plural(int n, String one, String many) => '$n ${n == 1 ? one : many}';

  /// Main amount and the line under it, for the list on screen.
  (double, String, Color) _headline() {
    final byaj = item.loan.kind == LoanKind.byaj;
    switch (view) {
      case CollectionView.overdue:
        final what = byaj
            ? '${_plural(item.overdueCount, 'month', 'months')} byaj'
            : _plural(item.overdueCount, 'kisht', 'kishte');
        return (
          item.overdueAmount,
          '$what · ${_plural(item.overdueDays, 'day', 'days')} late',
          AppColors.danger,
        );
      case CollectionView.today:
        return (
          item.dueTodayAmount,
          byaj ? 'Byaj due today' : 'Kisht due today',
          AppColors.byaj,
        );
      case CollectionView.upcoming:
        final from = item.upcomingFrom == null
            ? ''
            : ' · from ${shortDate(item.upcomingFrom!)}';
        final what = byaj
            ? _plural(item.upcomingCount, 'month byaj', 'months byaj')
            : _plural(item.upcomingCount, 'kisht', 'kishte');
        return (item.upcomingAmount, '$what$from', AppColors.primary);
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = item.loan;
    final name = l.borrowerName ?? 'Borrower';
    final (amount, line, color) = _headline();
    final extras = [
      (line, color),
      if (view != CollectionView.overdue && item.overdueAmount > 0)
        (
          '${inr(item.overdueAmount)} late (${_plural(item.overdueDays, 'day', 'days')})',
          AppColors.danger,
        ),
      if (view == CollectionView.overdue && item.dueTodayAmount > 0)
        ('${inr(item.dueTodayAmount)} also due today', AppColors.byaj),
      if (item.charges > 0)
        ('${inr(item.charges)} charges pending', AppColors.textSecondary),
      if (item.penalty > 0)
        (
          'Penalty ${inr(item.penalty)} pending (paid separately)',
          AppColors.danger,
        ),
    ];
    final collectLabel = item.collectNow > 0
        ? 'Collect ${inr(item.collectNow)}'
        : 'Collect';

    return Material(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(14, 12, 12, 12),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: const Color(0xFFEDEFF5)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CircleAvatar(
                    radius: 20,
                    backgroundColor: color.withValues(alpha: 0.12),
                    child: Text(
                      AppTheme.initials(name),
                      style: TextStyle(
                        fontWeight: FontWeight.w700,
                        color: color,
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        Text(
                          [?l.loanNumber, loanKindLabel(l)].join(' · '),
                          maxLines: 1,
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
                  Text(
                    inr(amount),
                    style: TextStyle(
                      fontSize: 16.5,
                      fontWeight: FontWeight.w800,
                      color: color,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 6),
              for (final (text, c) in extras)
                Padding(
                  padding: const EdgeInsets.only(left: 52, top: 2),
                  child: Text(
                    text,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: c,
                    ),
                  ),
                ),
              Padding(
                padding: const EdgeInsets.only(left: 52, top: 2),
                child: Text(
                  '${inr(l.totalOutstanding)} left on loan',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerRight,
                child: FilledButton.icon(
                  onPressed: onCollect,
                  style: FilledButton.styleFrom(
                    backgroundColor: AppColors.success,
                    minimumSize: const Size(0, 38),
                    padding: const EdgeInsets.symmetric(horizontal: 14),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                  ),
                  icon: const Icon(Icons.payments_rounded, size: 18),
                  label: Text(
                    collectLabel,
                    style: const TextStyle(fontWeight: FontWeight.w700),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
