import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../data/models/loan_preview.dart';
import '../../../reports/domain/reports_repository.dart';
import '../cubits/loans_list_cubit.dart';
import '../widgets/loan_card.dart';
import 'create_loan_page.dart';
import 'loan_details_page.dart';

/// Loans tab: Active / Closed, search by name, mobile or loan number.
class LoansPage extends StatefulWidget {
  const LoansPage({super.key});

  @override
  State<LoansPage> createState() => _LoansPageState();
}

class _LoansPageState extends State<LoansPage> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _give() async {
    final list = context.read<LoansListCubit>();
    final saved = await CreateLoanPage.open(context);
    if (saved != null) list.added(saved);
  }

  Future<void> _open(LoanPreview loan) async {
    final list = context.read<LoansListCubit>();
    await LoanDetailsPage.open(context, loan);
    list.load(); // numbers change with time (a kisht may have become late)
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<LoansListCubit, LoansListState>(
      builder: (context, state) {
        final cubit = context.read<LoansListCubit>();
        final active = state.counts[LoanStatus.active] ?? 0;
        final closed = state.counts[LoanStatus.closed] ?? 0;
        final cancelled = state.counts[LoanStatus.cancelled] ?? 0;
        final noLoansAtAll =
            state.status == LoansListStatus.success &&
            active + closed + cancelled == 0;

        return Column(
          children: [
            Container(
              color: AppColors.surface,
              padding: EdgeInsets.fromLTRB(
                20,
                MediaQuery.paddingOf(context).top + 16,
                20,
                0,
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            const Text(
                              'Loans',
                              style: TextStyle(
                                fontSize: 24,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.3,
                              ),
                            ),
                            if (active > 0)
                              Text(
                                '$active active',
                                style: const TextStyle(
                                  fontSize: 13,
                                  fontWeight: FontWeight.w500,
                                  color: AppColors.textMuted,
                                ),
                              ),
                          ],
                        ),
                      ),
                      if (!noLoansAtAll)
                        FilledButton.icon(
                          onPressed: _give,
                          style: FilledButton.styleFrom(
                            minimumSize: const Size(0, 40),
                            padding: const EdgeInsets.symmetric(horizontal: 14),
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(12),
                            ),
                          ),
                          icon: const Icon(Icons.add_card_rounded, size: 18),
                          label: const Text(
                            'Give loan',
                            style: TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                    ],
                  ),
                  if (!noLoansAtAll) ...[
                    const SizedBox(height: 14),
                    TextField(
                      controller: _search,
                      onChanged: cubit.search,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: 'Name, mobile, loan or vehicle no.',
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
                    const SizedBox(height: 6),
                    // Scrolls sideways on narrow phones when the Cancelled tab shows too.
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      child: Row(
                        children: [
                          _Tab(
                            label: 'Active',
                            count: active,
                            selected: state.tab == LoanStatus.active && !state.numberPending,
                            onTap: () => cubit.selectTab(LoanStatus.active),
                          ),
                          _Tab(
                            label: 'Closed',
                            count: closed,
                            selected: state.tab == LoanStatus.closed,
                            onTap: () => cubit.selectTab(LoanStatus.closed),
                          ),
                          // Vehicle loans whose number has not come yet (owner, 11 Dec 2026).
                          if (state.pendingCount > 0 || state.numberPending)
                            _Tab(
                              label: 'Number pending',
                              count: state.pendingCount,
                              selected: state.numberPending,
                              onTap: cubit.selectNumberPending,
                            ),
                          if (cancelled > 0 ||
                              state.tab == LoanStatus.cancelled)
                            _Tab(
                              label: 'Cancelled',
                              count: cancelled,
                              selected: state.tab == LoanStatus.cancelled,
                              onTap: () =>
                                  cubit.selectTab(LoanStatus.cancelled),
                            ),
                        ],
                      ),
                    ),
                    // Owner, 16 Dec 2026: the lender's own loans or one dealer's.
                    Align(
                      alignment: Alignment.centerLeft,
                      child: _AssignedToFilter(
                        value: state.assignedTo,
                        onChanged: cubit.filterAssignedTo,
                      ),
                    ),
                  ],
                ],
              ),
            ),
            Expanded(
              child: switch (state.status) {
                LoansListStatus.loading => const BorrowersSkeleton(),
                LoansListStatus.failure => BorrowersErrorState(
                  message: state.errorMessage,
                  onRetry: cubit.load,
                ),
                LoansListStatus.success when noLoansAtAll => BorrowerStateView(
                  icon: Icons.account_balance_wallet_outlined,
                  tint: AppColors.primary,
                  title: 'No loans yet',
                  message: 'Loans you give will show here with what is due and what is late.',
                  onRefresh: cubit.load,
                  action: FilledButton.icon(
                    onPressed: _give,
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 48),
                    ),
                    icon: const Icon(Icons.add_card_rounded),
                    label: const Text('Give loan'),
                  ),
                ),
                LoansListStatus.success when state.items.isEmpty =>
                  BorrowerStateView(
                    icon: state.search.isEmpty
                        ? Icons.inbox_outlined
                        : Icons.search_off_rounded,
                    tint: AppColors.textSecondary,
                    title: state.search.isEmpty
                        ? switch (state.tab) {
                            LoanStatus.closed => 'No closed loans yet',
                            LoanStatus.cancelled => 'No cancelled loans',
                            LoanStatus.active => 'No active loans',
                          }
                        : 'No loan matches "${state.search}"',
                    message: state.search.isEmpty
                        ? 'Fully paid loans move here.'
                        : 'Try a part of the name, the mobile number or the loan number.',
                    onRefresh: cubit.load,
                  ),
                LoansListStatus.success => RefreshIndicator(
                  onRefresh: cubit.load,
                  child: NotificationListener<ScrollNotification>(
                    onNotification: (n) {
                      if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) {
                        cubit.loadMore();
                      }
                      return false;
                    },
                    child: ListView.separated(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 110),
                      itemCount: state.items.length + (state.hasMore ? 1 : 0),
                      separatorBuilder: (_, _) => const SizedBox(height: 10),
                      itemBuilder: (context, i) {
                        if (i == state.items.length) {
                          return const Padding(
                            padding: EdgeInsets.all(16),
                            child: Center(child: CircularProgressIndicator()),
                          );
                        }
                        final loan = state.items[i];
                        return LoanCard(loan: loan, onTap: () => _open(loan));
                      },
                    ),
                  ),
                ),
              },
            ),
          ],
        );
      },
    );
  }
}

class _Tab extends StatelessWidget {
  const _Tab({
    required this.label,
    required this.count,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final int count;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      selected: selected,
      button: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.fromLTRB(4, 10, 14, 10),
          decoration: BoxDecoration(
            border: Border(
              bottom: BorderSide(
                color: selected ? AppColors.primary : Colors.transparent,
                width: 2.5,
              ),
            ),
          ),
          child: Row(
            children: [
              Text(
                label,
                style: TextStyle(
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  color: selected ? AppColors.primary : AppColors.textSecondary,
                ),
              ),
              const SizedBox(width: 6),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 1),
                decoration: BoxDecoration(
                  color: selected ? AppColors.primary : AppColors.surfaceMuted,
                  borderRadius: BorderRadius.circular(99),
                ),
                child: Text(
                  '$count',
                  style: TextStyle(
                    fontSize: 11.5,
                    fontWeight: FontWeight.w800,
                    color: selected ? Colors.white : AppColors.textSecondary,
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

/// "Assigned to: All ▾" — opens a list of All, the own business and the
/// dealers already used on loans (names from the server; offline: no dealers).
class _AssignedToFilter extends StatelessWidget {
  const _AssignedToFilter({required this.value, required this.onChanged});

  /// null = all, "self" = own loans, else a dealer name.
  final String? value;
  final ValueChanged<String?> onChanged;

  static const _self = 'self';

  String get _label => switch (value) {
    null => 'All',
    _self => kOwnBusiness,
    final name => name,
  };

  Future<void> _choose(BuildContext context) async {
    List<String> dealers = const [];
    try {
      dealers = await context.read<ReportsRepository>().dealers();
    } catch (_) {
      // Offline or no list: All and the own business still work.
    }
    if (!context.mounted) return;
    final picked = await showModalBottomSheet<(String?,)>(
      context: context,
      useSafeArea: true,
      isScrollControlled: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (sheet) {
        Widget option(String? v, String label) => ListTile(
          title: Text(label),
          trailing: v == value
              ? const Icon(Icons.check_rounded, color: AppColors.primary)
              : null,
          onTap: () => Navigator.pop(sheet, (v,)),
        );
        return ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheet).height * 0.7,
          ),
          child: ListView(
            shrinkWrap: true,
            padding: const EdgeInsets.symmetric(vertical: 12),
            children: [
              const Padding(
                padding: EdgeInsets.fromLTRB(16, 4, 16, 8),
                child: Text(
                  'Assigned to',
                  style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
                ),
              ),
              option(null, 'All'),
              option(_self, kOwnBusiness),
              for (final d in dealers) option(d, d),
            ],
          ),
        );
      },
    );
    if (picked != null) onChanged(picked.$1);
  }

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
      child: ActionChip(
        key: const Key('loans-assigned-to'),
        avatar: Icon(
          Icons.handshake_rounded,
          size: 18,
          color: value == null ? AppColors.textSecondary : AppColors.primary,
        ),
        label: Text('Assigned to: $_label'),
        onPressed: () => _choose(context),
      ),
    );
  }
}
