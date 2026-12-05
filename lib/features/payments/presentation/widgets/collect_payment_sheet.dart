import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../loans/data/models/loan_draft.dart';
import '../../../loans/data/models/loan_preview.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../data/models/payment_models.dart';
import '../../domain/payments_repository.dart';
import '../cubits/collect_payment_cubit.dart';

/// Bottom sheet to take money for a loan. Returns the saved payment and the
/// loan after it, or null if closed without saving.
class CollectPaymentSheet extends StatefulWidget {
  const CollectPaymentSheet({super.key, this.initialAmount});

  /// Amount typed in when the sheet opens (e.g. late + today from Collections).
  final double? initialAmount;

  static Future<PaymentResult?> show(
    BuildContext context,
    LoanPreview loan, {
    double? initialAmount,
  }) => showModalBottomSheet<PaymentResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => BlocProvider(
      create: (_) =>
          CollectPaymentCubit(context.read<PaymentsRepository>(), loan),
      child: CollectPaymentSheet(initialAmount: initialAmount),
    ),
  );

  @override
  State<CollectPaymentSheet> createState() => _CollectPaymentSheetState();
}

class _CollectPaymentSheetState extends State<CollectPaymentSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    final cubit = context.read<CollectPaymentCubit>();
    _amount.addListener(() => cubit.setAmount(parseAmount(_amount.text)));
    _note.addListener(() => cubit.setNote(_note.text));
    final start = widget.initialAmount;
    if (start != null && start > 0) _quick(start);
  }

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  void _quick(double value) {
    _amount.text = plainNumber(double.parse(value.toStringAsFixed(2)));
    _amount.selection = TextSelection.collapsed(offset: _amount.text.length);
  }

  Future<void> _pickDate(CollectPaymentCubit cubit, LoanPreview loan) async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    // Not before the loan date or the last payment, not in the future.
    final earliest = loan.lastPaymentOn ?? loan.givenOn;
    final first = earliest.isAfter(today) ? today : earliest;
    final picked = await showDatePicker(
      context: context,
      initialDate: cubit.state.date,
      firstDate: first,
      lastDate: today,
    );
    if (picked != null) cubit.setDate(picked);
  }

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CollectPaymentCubit>();
    final loan = cubit.loan;
    return BlocConsumer<CollectPaymentCubit, CollectPaymentState>(
      listenWhen: (a, b) => a.result == null && b.result != null,
      listener: (context, state) => Navigator.of(context).pop(state.result),
      builder: (context, state) {
        final quick = <(String, double)>[
          if (loan.overdueAmount > 0)
            ('Late ${inr(loan.overdueAmount)}', loan.overdueAmount),
          if (loan.nextDue != null)
            (
              loan.kind == LoanKind.byaj
                  ? 'Byaj ${inr(loan.nextDue!.amount)}'
                  : 'Next kisht ${inr(loan.nextDue!.amount)}',
              loan.nextDue!.amount,
            ),
          if (loan.totalOutstanding > 0)
            ('Full ${inr(loan.totalOutstanding)}', loan.totalOutstanding),
        ];
        return Padding(
          padding: EdgeInsets.only(
            bottom: MediaQuery.viewInsetsOf(context).bottom,
          ),
          // The form scrolls; the Collect button stays pinned at the bottom, so it is
          // always in sight even when the split runs over many kishte.
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Flexible(
                child: SingleChildScrollView(
                  padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: Container(
                          width: 40,
                          height: 4,
                          decoration: BoxDecoration(
                            color: const Color(0xFFD9DCE5),
                            borderRadius: BorderRadius.circular(99),
                          ),
                        ),
                      ),
                      const SizedBox(height: 14),
                      const Text(
                        'Collect payment',
                        style: TextStyle(
                          fontSize: 19,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        [?loan.borrowerName, ?loan.loanNumber].join(' · '),
                        style: const TextStyle(color: AppColors.textMuted),
                      ),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (label, value) in quick)
                            ActionChip(
                              label: Text(label),
                              onPressed: () => _quick(value),
                            ),
                        ],
                      ),
                      const SizedBox(height: 14),
                      TextField(
                        controller: _amount,
                        autofocus: true,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        inputFormatters: moneyFormatters,
                        style: const TextStyle(
                          fontSize: 22,
                          fontWeight: FontWeight.w800,
                        ),
                        decoration: const InputDecoration(
                          labelText: 'Amount received',
                          prefixText: '₹ ',
                        ),
                      ),
                      const SizedBox(height: 12),
                      DateTile(
                        label: 'Received on',
                        value: state.date,
                        onTap: () => _pickDate(cubit, loan),
                      ),
                      const FieldLabel('Paid by'),
                      ChoiceRow<PaymentMode>(
                        options: {
                          for (final m in PaymentMode.values) m: m.label,
                        },
                        selected: state.mode,
                        onSelected: cubit.setMode,
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _note,
                        maxLength: 200,
                        decoration: const InputDecoration(
                          labelText: 'Note (optional)',
                          hintText: 'UPI ref no., who paid, …',
                          counterText: '',
                        ),
                      ),
                      const SizedBox(height: 14),
                      _SplitCard(state: state, loan: loan),
                    ],
                  ),
                ),
              ),
              DecoratedBox(
                decoration: const BoxDecoration(
                  color: Colors.white,
                  border: Border(top: BorderSide(color: Color(0xFFEDEFF5))),
                ),
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (state.saveError != null)
                        Padding(
                          padding: const EdgeInsets.only(bottom: 10),
                          child: Text(
                            state.saveError!,
                            style: const TextStyle(
                              color: AppColors.danger,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                      SizedBox(
                        height: 52,
                        child: FilledButton(
                          onPressed: state.canSave ? cubit.save : null,
                          style: FilledButton.styleFrom(
                            backgroundColor: AppColors.success,
                            shape: RoundedRectangleBorder(
                              borderRadius: BorderRadius.circular(16),
                            ),
                          ),
                          child: state.saving
                              ? const SizedBox(
                                  width: 22,
                                  height: 22,
                                  child: CircularProgressIndicator(
                                    strokeWidth: 2.5,
                                    color: Colors.white,
                                  ),
                                )
                              : Text(
                                  (state.amount ?? 0) > 0
                                      ? 'Collect ${inr(state.amount!)}'
                                      : 'Collect',
                                  style: const TextStyle(
                                    fontSize: 16,
                                    fontWeight: FontWeight.w700,
                                  ),
                                ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}

/// Where the money will go, as the server worked it out.
class _SplitCard extends StatelessWidget {
  const _SplitCard({required this.state, required this.loan});

  final CollectPaymentState state;
  final LoanPreview loan;

  @override
  Widget build(BuildContext context) {
    final p = state.preview;
    final Widget body;
    if (state.splitStatus == SplitStatus.failure) {
      body = Text(
        state.splitError ?? '',
        style: const TextStyle(
          color: AppColors.danger,
          fontWeight: FontWeight.w600,
        ),
      );
    } else if (p == null) {
      body = Text(
        state.splitStatus == SplitStatus.loading
            ? 'Working out where the money goes…'
            : 'Enter the amount to see where it goes.',
        style: const TextStyle(color: AppColors.textMuted),
      );
    } else {
      final s = p.split;
      final byaj = loan.kind == LoanKind.byaj;
      body = Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (s.charges > 0)
            AmountLine(label: 'Charges', value: inr(s.charges)),
          if (s.penalty > 0)
            AmountLine(
              label: 'Penalty',
              value: inr(s.penalty),
              valueColor: AppColors.danger,
            ),
          if (s.interest > 0)
            AmountLine(
              label: byaj ? 'Byaj' : 'Interest',
              value: inr(s.interest),
              valueColor: AppColors.byaj,
            ),
          if (s.principal > 0)
            AmountLine(label: 'Principal', value: inr(s.principal)),
          if (s.kishte.isNotEmpty)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                s.kishte
                    .map((k) => 'Kisht ${k.no}: ${inr(k.total)}')
                    .join('  ·  '),
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          const Divider(height: 18),
          p.closesLoan
              ? const Row(
                  children: [
                    Icon(
                      Icons.check_circle_rounded,
                      color: AppColors.success,
                      size: 18,
                    ),
                    SizedBox(width: 8),
                    Text(
                      'This clears the whole loan',
                      style: TextStyle(
                        fontWeight: FontWeight.w800,
                        color: AppColors.success,
                      ),
                    ),
                  ],
                )
              : AmountLine(
                  label: 'Still to collect after this',
                  value: inr(p.dueAfter),
                  strong: true,
                ),
        ],
      );
    }
    return Container(
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'GOES TO · ${AppTheme.date(state.date)}',
            style: const TextStyle(
              fontSize: 12,
              fontWeight: FontWeight.w800,
              color: AppColors.textSecondary,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 8),
          body,
        ],
      ),
    );
  }
}
