import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../documents/receipt_sheet.dart';
import '../../../loans/data/models/loan_draft.dart';
import '../../../loans/presentation/pages/loan_details_page.dart';
import '../../../loans/presentation/widgets/loan_card.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../../payments/presentation/widgets/collect_payment_sheet.dart';
import '../../data/models/collection_models.dart';
import '../../data/models/dues_models.dart';
import '../cubits/dues_cubit.dart';

/// Collections by date (client requirement #2, 11 Dec 2026): what is still to
/// collect — or still late — on a date, a month or a range. Collect from the card.
class CollectionsPage extends StatefulWidget {
  const CollectionsPage({super.key});

  /// From Home: Collect Payment → today; Overdue → every late kisht;
  /// Due This Week → the next 7 days.
  static Future<void> open(
    BuildContext context, [
    CollectionView view = CollectionView.today,
  ]) => Navigator.of(context).pushNamed(AppRoutes.collections, arguments: view);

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

  Future<void> _collect(DueItem item) async {
    final cubit = context.read<DuesCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await CollectPaymentSheet.show(
      context,
      item.loan,
      initialAmount: item.amount,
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
          persist: false,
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

  Future<void> _open(DueItem item) async {
    final cubit = context.read<DuesCubit>();
    await LoanDetailsPage.open(context, item.loan);
    cubit.load(); // a payment, penalty or settle may have happened there
  }

  Future<void> _pickDate(DuesCubit cubit, DuesState state) async {
    final t = cubit.today;
    final picked = await showDatePicker(
      context: context,
      initialDate: state.dates.from ?? t,
      firstDate: DateTime(2000),
      lastDate: state.mode == DuesMode.overdue ? t : DateTime(t.year + 5),
    );
    if (picked != null) cubit.selectDate(picked);
  }

  Future<void> _pickRange(DuesCubit cubit, DuesState state) async {
    final t = cubit.today;
    final last = state.mode == DuesMode.overdue ? t : DateTime(t.year + 5);
    final picked = await showDateRangePicker(
      context: context,
      firstDate: DateTime(2000),
      lastDate: last,
      initialDateRange: state.dates.from == null
          ? null
          : DateTimeRange(
              start: state.dates.from!,
              end: state.dates.to ?? state.dates.from!,
            ),
    );
    if (picked != null) cubit.selectRange(picked.start, picked.end);
  }

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<DuesCubit, DuesState>(
      builder: (context, state) {
        final cubit = context.read<DuesCubit>();
        final overdue = state.mode == DuesMode.overdue;
        final presets = <(DuesPreset, String)>[
          if (overdue)
            (DuesPreset.allLate, 'All late')
          else
            (DuesPreset.today, 'Today'),
          if (!overdue) (DuesPreset.nextWeek, 'Next 7 days'),
          (DuesPreset.thisMonth, 'This month'),
        ];
        return Scaffold(
          backgroundColor: AppColors.background,
          appBar: AppBar(
            title: Text(
              overdue ? 'Overdue' : 'Collect payment',
              style: const TextStyle(fontWeight: FontWeight.w800),
            ),
            backgroundColor: AppColors.surface,
            surfaceTintColor: Colors.transparent,
          ),
          // The controls scroll away with the list, so the cards get the whole screen.
          body: _body(
            context,
            state,
            cubit,
            header: Container(
              color: AppColors.surface,
              padding: const EdgeInsets.fromLTRB(16, 4, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  SegmentedButton<DuesMode>(
                    segments: const [
                      ButtonSegment(
                        value: DuesMode.collect,
                        label: Text('To collect'),
                      ),
                      ButtonSegment(
                        value: DuesMode.overdue,
                        label: Text('Overdue'),
                      ),
                    ],
                    selected: {state.mode},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => cubit.selectMode(s.first),
                  ),
                  const SizedBox(height: 10),
                  Wrap(
                    spacing: 8,
                    runSpacing: 4,
                    children: [
                      for (final (p, label) in presets)
                        ChoiceChip(
                          label: Text(label),
                          selected: state.dates.preset == p,
                          onSelected: (_) => cubit.selectPreset(p),
                        ),
                      ChoiceChip(
                        label: const Text('Pick date'),
                        selected: state.dates.preset == DuesPreset.date,
                        onSelected: (_) => _pickDate(cubit, state),
                      ),
                      ChoiceChip(
                        label: const Text('Pick range'),
                        selected: state.dates.preset == DuesPreset.range,
                        onSelected: (_) => _pickRange(cubit, state),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  // Like the client's screen: the chosen dates in a box, tap to change.
                  InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () => state.dates.preset == DuesPreset.range
                        ? _pickRange(cubit, state)
                        : _pickDate(cubit, state),
                    child: InputDecorator(
                      decoration: const InputDecoration(
                        labelText: 'Search by Date',
                        prefixIcon: Icon(Icons.calendar_month_rounded),
                        isDense: true,
                      ),
                      child: Text(
                        state.dates.text,
                        key: const Key('dues-dates'),
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                  const SizedBox(height: 10),
                  _TotalCard(state: state),
                  const SizedBox(height: 10),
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
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _body(
    BuildContext context,
    DuesState state,
    DuesCubit cubit, {
    required Widget header,
  }) {
    final items = state.items;
    // The header on top, then [rest] filling the space left (states) or the cards.
    Widget page(List<Widget> rest) => RefreshIndicator(
      onRefresh: cubit.load,
      child: NotificationListener<ScrollNotification>(
        onNotification: (n) {
          if (n.metrics.pixels > n.metrics.maxScrollExtent - 300) {
            cubit.loadMore();
          }
          return false;
        },
        child: CustomScrollView(
          slivers: [
            SliverToBoxAdapter(child: header),
            ...rest,
          ],
        ),
      ),
    );
    Widget fill(Widget child) => page([SliverFillRemaining(child: child)]);
    if (state.status == DuesStatus.failure) {
      return fill(
        BorrowersErrorState(message: state.errorMessage, onRetry: cubit.load),
      );
    }
    if (state.status == DuesStatus.loading && items.isEmpty) {
      return fill(const BorrowersSkeleton());
    }
    if (items.isEmpty) {
      final searching = state.search.isNotEmpty;
      final overdue = state.mode == DuesMode.overdue;
      return fill(
        BorrowerStateView(
          icon: searching ? Icons.search_off_rounded : Icons.task_alt_rounded,
          tint: searching ? AppColors.textSecondary : AppColors.success,
          title: searching
              ? 'No one matches "${state.search}"'
              : overdue
              ? 'Nothing late on ${state.dates.text}'
              : 'Nothing to collect on ${state.dates.text}',
          message: searching
              ? 'Try a part of the name, the mobile, the loan or the vehicle number.'
              : 'Choose another date, month or range.',
          onRefresh: cubit.load,
        ),
      );
    }
    final loans = state.data?.loans ?? items.length;
    return page([
      SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        sliver: SliverList.separated(
          itemCount: items.length + 1,
          separatorBuilder: (_, _) => const SizedBox(height: 12),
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
                        loans == 1 ? '1 loan' : 'All $loans loans shown',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    );
            }
            return DueCard(
              item: items[i],
              mode: state.mode,
              onTap: () => _open(items[i]),
              onCollect: () => _collect(items[i]),
            );
          },
        ),
      ),
    ]);
  }
}

/// "Total to collect ₹62,782 · 12 loans" (Overdue: "Total late …").
class _TotalCard extends StatelessWidget {
  const _TotalCard({required this.state});

  final DuesState state;

  @override
  Widget build(BuildContext context) {
    final d = state.data;
    final overdue = state.mode == DuesMode.overdue;
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 16),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        children: [
          Text(
            overdue ? 'Total late' : 'Total to collect',
            style: const TextStyle(color: AppColors.onNavyMuted, fontSize: 13),
          ),
          Text(
            d == null ? '…' : inr(d.total),
            key: const Key('dues-total'),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 24,
              fontWeight: FontWeight.w800,
            ),
          ),
          if (d != null)
            Text(
              '${d.loans} ${d.loans == 1 ? 'loan' : 'loans'} · ${d.kishteCount} ${d.kishteCount == 1 ? 'EMI' : 'EMIs'}',
              style: const TextStyle(
                color: AppColors.onNavyMuted,
                fontSize: 12.5,
              ),
            ),
        ],
      ),
    );
  }
}

/// One loan, laid out like the client's screen: the vehicle number on top (only
/// when the loan has one), customer, type, agreement (loan) number, amount;
/// the kisht dates; Collect.
class DueCard extends StatelessWidget {
  const DueCard({
    super.key,
    required this.item,
    required this.mode,
    required this.onTap,
    required this.onCollect,
  });

  final DueItem item;
  final DuesMode mode;
  final VoidCallback onTap;
  final VoidCallback onCollect;

  static String _d(DateTime x) =>
      '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}';

  /// "Kisht 3 · due 11/12" / "3 kishte · 08/12 – 10/12" / "… · 5 days late".
  String get _whenLine {
    final k = item.kishte;
    final what = k.length == 1
        ? (k.first.no == null ? 'Byaj' : '${emiWord(item.loan)} ${k.first.no}')
        : '${k.length} ${item.loan.kind == LoanKind.byaj ? 'months byaj' : emiWord(item.loan, plural: true)}';
    final dates = k.isEmpty
        ? ''
        : k.length == 1
        ? 'due ${_d(k.first.dueOn)}'
        : '${_d(k.first.dueOn)} – ${_d(k.last.dueOn)}';
    final late = item.daysLate > 0
        ? ' · ${item.daysLate} ${item.daysLate == 1 ? 'day' : 'days'} late'
        : '';
    return '$what · $dates$late';
  }

  @override
  Widget build(BuildContext context) {
    final l = item.loan;
    final vehicle = l.asset?.vehicleNumber;
    final late = item.daysLate > 0;
    final accent = late ? AppColors.danger : AppColors.primary;
    Widget field(
      String label,
      String value, {
      bool strong = false,
      Color? color,
    }) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          style: const TextStyle(fontSize: 11.5, color: AppColors.textMuted),
        ),
        Text(
          value,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            fontSize: 14.5,
            fontWeight: strong ? FontWeight.w800 : FontWeight.w700,
            color: color,
          ),
        ),
      ],
    );

    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFEDEFF5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Vehicle number on top only when the loan has one (owner: no "Reg. No." field).
            if ((vehicle ?? '').isNotEmpty)
              Container(
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                color: accent.withValues(alpha: 0.10),
                child: Text(
                  'Vehicle no. : $vehicle',
                  style: TextStyle(fontWeight: FontWeight.w800, color: accent),
                ),
              ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: field('Customer name', l.borrowerName ?? '-'),
                      ),
                      Expanded(flex: 2, child: field('Type', loanKindLabel(l))),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        flex: 3,
                        child: field('Agreement no.', l.loanNumber ?? '-'),
                      ),
                      Expanded(
                        flex: 2,
                        child: field(
                          mode == DuesMode.overdue ? 'Late amount' : 'Amount',
                          inr(item.amount),
                          strong: true,
                          color: accent,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _whenLine,
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w600,
                      color: late ? AppColors.danger : AppColors.textSecondary,
                    ),
                  ),
                  if ((l.borrowerMobile ?? '').isNotEmpty)
                    Text(
                      l.borrowerMobile!,
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                  if (l.penaltyLeft > 0)
                    Text(
                      'Penalty ${inr(l.penaltyLeft)} pending (paid separately)',
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.danger,
                      ),
                    ),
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
                        'Collect ${inr(item.amount)}',
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
