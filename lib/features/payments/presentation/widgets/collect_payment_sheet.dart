import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../loans/data/models/loan_draft.dart';
import '../../../loans/data/models/loan_preview.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../../staff/data/models/staff_models.dart' show StaffCollection;
import '../../data/models/payment_models.dart';
import '../../domain/payments_repository.dart';
import '../cubits/collect_payment_cubit.dart';
import '../../../loans/presentation/widgets/loan_card.dart' show emiWord;

/// Bottom sheet to take money for a loan. Returns the saved payment and the
/// loan after it, or null if closed without saving.
class CollectPaymentSheet extends StatefulWidget {
  const CollectPaymentSheet({super.key, this.initialAmount});

  /// Amount typed in when the sheet opens (e.g. late + today from Collections).
  final double? initialAmount;

  /// [purpose]: start on Kisht or Penalty (default: Penalty only when nothing
  /// but penalty is left).
  static Future<PaymentResult?> show(
    BuildContext context,
    LoanPreview loan, {
    double? initialAmount,
    PaymentPurpose? purpose,
  }) => showModalBottomSheet<PaymentResult>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => BlocProvider(
      create: (_) => CollectPaymentCubit(
        context.read<PaymentsRepository>(),
        loan,
        purpose:
            purpose ??
            (loan.onlyPenaltyLeft
                ? PaymentPurpose.penalty
                : PaymentPurpose.kisht),
      ),
      child: CollectPaymentSheet(initialAmount: initialAmount),
    ),
  );

  @override
  State<CollectPaymentSheet> createState() => _CollectPaymentSheetState();
}

class _CollectPaymentSheetState extends State<CollectPaymentSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();

  /// Collected by employees on this loan, not approved yet.
  List<StaffCollection> _waiting = const [];

  @override
  void initState() {
    super.initState();
    final cubit = context.read<CollectPaymentCubit>();
    _amount.addListener(() => cubit.setAmount(parseAmount(_amount.text)));
    _note.addListener(() => cubit.setNote(_note.text));
    final start = widget.initialAmount;
    if (start != null && start > 0) _quick(start);
    _loadWaiting(cubit.loan.id);
  }

  /// Only a warning, so a failure here does not stop collecting.
  Future<void> _loadWaiting(String? loanId) async {
    if (loanId == null) return;
    try {
      final waiting = await context.read<PaymentsRepository>().waitingOnLoan(
        loanId,
      );
      if (mounted) setState(() => _waiting = waiting);
    } catch (_) {}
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

  /// Kisht ↔ penalty: the typed amount belonged to the other one, so it is cleared.
  void _switchTo(CollectPaymentCubit cubit, PaymentPurpose purpose) {
    if (purpose == cubit.state.purpose) return;
    cubit.setPurpose(purpose);
    _amount.clear();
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
        final forPenalty = state.purpose == PaymentPurpose.penalty;
        // Kishte and penalty are apart (owner, 6 Dec 2026): no chip mixes them.
        final kishteAll = loan.kishteLeft + loan.pendingCharges;
        final quick = forPenalty
            ? <(String, double)>[
                if (loan.penaltyLeft > 0)
                  ('All penalty ${inr(loan.penaltyLeft)}', loan.penaltyLeft),
              ]
            : <(String, double)>[
                if (loan.overdueAmount > 0)
                  ('Late ${inr(loan.overdueAmount)}', loan.overdueAmount),
                if (loan.nextDue != null)
                  (
                    loan.kind == LoanKind.byaj
                        ? 'Byaj ${inr(loan.nextDue!.amount)}'
                        : 'Next ${emiWord(loan)} ${inr(loan.nextDue!.amount)}',
                    loan.nextDue!.amount,
                  ),
                if (kishteAll > 0) ('All ${emiWord(loan, plural: true)} ${inr(kishteAll)}', kishteAll),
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
                      const SizedBox(height: 14),
                      if (_waiting.isNotEmpty) ...[
                        _WaitingBox(waiting: _waiting),
                        const SizedBox(height: 14),
                      ],
                      if (loan.penaltyLeft > 0) ...[
                        const FieldLabel('Paying for'),
                        SegmentedButton<PaymentPurpose>(
                          segments: [
                            ButtonSegment(
                              value: PaymentPurpose.kisht,
                              enabled: !loan.onlyPenaltyLeft,
                              label: Text(
                                loan.kind == LoanKind.byaj
                                    ? 'Byaj / loan'
                                    : emiWord(loan),
                              ),
                            ),
                            ButtonSegment(
                              value: PaymentPurpose.penalty,
                              label: Text('Penalty ${inr(loan.penaltyLeft)}'),
                            ),
                          ],
                          selected: {state.purpose},
                          showSelectedIcon: false,
                          onSelectionChanged: (p) => _switchTo(cubit, p.first),
                        ),
                        const SizedBox(height: 10),
                        _PenaltyBox(
                          loan: loan,
                          forPenalty: forPenalty,
                          onCollectPenalty: () =>
                              _switchTo(cubit, PaymentPurpose.penalty),
                        ),
                        const SizedBox(height: 12),
                      ],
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
                        decoration: InputDecoration(
                          labelText: forPenalty
                              ? 'Penalty received'
                              : 'Amount received',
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
                                      ? (state.purpose == PaymentPurpose.penalty
                                            ? 'Collect penalty ${inr(state.amount!)}'
                                            : 'Collect ${inr(state.amount!)}')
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

/// Stops the same money being entered twice (once by an employee, once here).
class _WaitingBox extends StatelessWidget {
  const _WaitingBox({required this.waiting});

  final List<StaffCollection> waiting;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(12),
    decoration: BoxDecoration(
      color: AppColors.byajSoft,
      borderRadius: BorderRadius.circular(14),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Already collected, waiting for your approval',
          style: TextStyle(fontWeight: FontWeight.w800, color: AppColors.byaj),
        ),
        for (final c in waiting)
          Text(
            '${inr(c.amount)} by ${c.employeeName} on '
            '${AppTheme.date(c.date)} · ${c.receiptNo}',
          ),
        const SizedBox(height: 4),
        const Text(
          'Do not enter the same money again. If this is other money, approve '
          'the waiting one first.',
          style: TextStyle(fontSize: 12, color: AppColors.textSecondary),
        ),
      ],
    ),
  );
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
                    .map((k) => '${emiWord(loan)} ${k.no}: ${inr(k.total)}')
                    .join('  ·  '),
                style: const TextStyle(
                  fontSize: 12.5,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          const Divider(height: 18),
          if (!p.closesLoan) ..._after(s),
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
    return _card(body);
  }

  /// Kishte and penalty left after this payment, each on its own line.
  List<Widget> _after(PaymentSplit s) {
    // Only when penalty is involved; otherwise the total line below says it all.
    if (loan.penaltyLeft <= 0 && s.penalty <= 0) return const [];
    final kishteAfter =
        (loan.kishteLeft +
                loan.pendingCharges -
                s.charges -
                s.interest -
                s.principal)
            .clamp(0, double.infinity)
            .toDouble();
    final penaltyAfter = (loan.penaltyLeft - s.penalty)
        .clamp(0, double.infinity)
        .toDouble();
    return [
      AmountLine(label: '${emiWord(loan, plural: true)} left after this', value: inr(kishteAfter)),
      if (penaltyAfter > 0 || s.penalty > 0)
        AmountLine(
          label: state.purpose == PaymentPurpose.penalty
              ? 'Penalty left after this'
              : 'Penalty (paid separately)',
          value: inr(penaltyAfter),
          valueColor: AppColors.danger,
        ),
    ];
  }

  Widget _card(Widget body) {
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

/// Penalty due, always on its own (never inside a kisht amount).
class _PenaltyBox extends StatelessWidget {
  const _PenaltyBox({
    required this.loan,
    required this.forPenalty,
    required this.onCollectPenalty,
  });

  final LoanPreview loan;
  final bool forPenalty;
  final VoidCallback onCollectPenalty;

  @override
  Widget build(BuildContext context) {
    final paidOrWaived = loan.penaltyPaid + loan.penaltyWaived;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
      decoration: BoxDecoration(
        color: AppColors.dangerSoft,
        borderRadius: BorderRadius.circular(14),
      ),
      child: Row(
        children: [
          const Icon(Icons.gavel_rounded, size: 18, color: AppColors.danger),
          const SizedBox(width: 8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Penalty due ${inr(loan.penaltyLeft)}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.danger,
                  ),
                ),
                Text(
                  forPenalty
                      ? (paidOrWaived > 0
                            ? 'Of ${inr(loan.penaltyTotal)}; ${inr(paidOrWaived)} paid or waived. Any part can be paid.'
                            : 'Any part can be paid; the rest stays due.')
                      : loan.onlyPenaltyLeft
                      ? 'All ${emiWord(loan, plural: true)} are paid; only penalty is left.'
                      : 'Not part of the ${emiWord(loan)}. Collected separately.',
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textSecondary,
                  ),
                ),
              ],
            ),
          ),
          if (!forPenalty)
            TextButton(
              onPressed: onCollectPenalty,
              child: const Text('Collect penalty'),
            ),
        ],
      ),
    );
  }
}

/// The "received" message after a payment, with kishte and penalty apart.
/// [from]: the borrower's name, when the screen lists many borrowers.
String paymentResultText(PaymentResult r, {String? from}) {
  final who = from == null ? '' : ' from $from';
  final loan = r.loan;
  if (loan.status == LoanStatus.closed) {
    return from == null
        ? '${inr(r.payment.amount)} received · loan fully paid'
        : '${inr(r.payment.amount)}$who · loan fully paid';
  }
  if (r.payment.purpose == PaymentPurpose.penalty) {
    return loan.penaltyLeft > 0
        ? 'Penalty ${inr(r.payment.amount)} received$who · ${inr(loan.penaltyLeft)} penalty left'
        : 'Penalty ${inr(r.payment.amount)} received$who · no penalty left';
  }
  final kishte = loan.kishteLeft + loan.pendingCharges;
  final penalty = loan.penaltyLeft > 0
      ? ' + penalty ${inr(loan.penaltyLeft)}'
      : '';
  return from == null
      ? '${inr(r.payment.amount)} received · ${inr(kishte)} left$penalty'
      : '${inr(r.payment.amount)}$who · ${inr(kishte)} left$penalty';
}
