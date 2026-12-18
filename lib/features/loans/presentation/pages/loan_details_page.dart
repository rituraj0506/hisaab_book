import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../documents/receipt_sheet.dart';
import '../../../documents/statement_sheet.dart';
import '../../../payments/presentation/widgets/cancel_loan_dialog.dart';
import '../../../payments/presentation/widgets/collect_payment_sheet.dart';
import '../../../payments/presentation/widgets/settle_sheet.dart';
import '../../../payments/domain/payments_repository.dart';
import '../../../payments/presentation/widgets/loan_history.dart';
import '../../../payments/presentation/widgets/penalty_dialog.dart';
import '../../data/models/loan_draft.dart';
import 'create_loan_page.dart';
import '../../data/models/loan_preview.dart';
import '../cubits/loan_details_cubit.dart';
import '../widgets/kisht_sheet.dart';
import '../widgets/loan_card.dart';
import '../widgets/loan_form_widgets.dart';
import '../widgets/loan_purpose_card.dart';

/// One loan: what is due, what is late, every kisht and the loan terms.
class LoanDetailsPage extends StatelessWidget {
  const LoanDetailsPage({super.key});

  /// Opens [loan] (a list item is shown at once, then the full loan loads).
  static Future<void> open(BuildContext context, LoanPreview loan) =>
      Navigator.of(context).pushNamed(AppRoutes.loanDetails, arguments: loan);

  Future<void> _collect(BuildContext context, LoanPreview loan) async {
    final cubit = context.read<LoanDetailsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await CollectPaymentSheet.show(context, loan);
    if (result == null) return;
    cubit.replaced(result.loan);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          backgroundColor: AppColors.success,
          content: Text(paymentResultText(result)),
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

  @override
  Widget build(BuildContext context) {
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: BlocBuilder<LoanDetailsCubit, LoanDetailsState>(
        builder: (context, state) {
          final l = state.loan;
          final cubit = context.read<LoanDetailsCubit>();
          return Scaffold(
            backgroundColor: AppColors.background,
            body: RefreshIndicator(
              onRefresh: cubit.load,
              edgeOffset: MediaQuery.paddingOf(context).top,
              child: ListView(
                padding: const EdgeInsets.only(bottom: 32),
                children: [
                  _Header(loan: l),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        if (state.errorMessage != null)
                          InfoNote.warning(text: state.errorMessage!),
                        StandingChip(standing: LoanStanding.of(l)),
                        const SizedBox(height: 14),
                        // What the loan is for + vehicle number (may come later).
                        if (state.loaded || l.purpose != null || l.asset != null) ...[
                          LoanPurposeCard(loan: l, onChanged: cubit.replaced),
                          const SizedBox(height: 14),
                        ],
                        if (l.kind == LoanKind.byaj)
                          _ByajCard(loan: l)
                        else if (!state.loaded)
                          const Padding(
                            padding: EdgeInsets.all(24),
                            child: Center(child: CircularProgressIndicator()),
                          )
                        else ...[
                          _KishtStrip(loan: l),
                          const SizedBox(height: 14),
                          _KishteList(loan: l),
                        ],
                        const SizedBox(height: 14),
                        if (l.id != null) ...[
                          LoanHistory(
                            loanId: l.id!,
                            version: state.version,
                            onUndone: cubit.replaced,
                            loan: l,
                          ),
                          const SizedBox(height: 14),
                        ],
                        _TermsCard(loan: l),
                        const SizedBox(height: 14),
                        const InfoNote(
                          icon: Icons.lock_outline_rounded,
                          text:
                              'A saved loan\'s amounts cannot be edited or deleted. A wrong payment can '
                              'be undone from History (latest one, within 7 days). Purpose and '
                              'vehicle numbers can be changed above.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            bottomNavigationBar: l.status == LoanStatus.active && l.id != null
                ? _CollectBar(onCollect: () => _collect(context, l))
                : null,
          );
        },
      ),
    );
  }
}

class _CollectBar extends StatelessWidget {
  const _CollectBar({required this.onCollect});

  final VoidCallback onCollect;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: onCollect,
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.success,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.payments_rounded, size: 20),
            label: const Text(
              'Collect payment',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header({required this.loan});

  final LoanPreview loan;

  Future<void> _settle(BuildContext context, LoanPreview loan) async {
    final cubit = context.read<LoanDetailsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await SettleSheet.show(context, loan);
    if (result == null) return;
    cubit.replaced(result.loan);
    final discount = result.payment.split?.discount ?? 0;
    messenger.showSnackBar(
      SnackBar(
        backgroundColor: AppColors.success,
        content: Text(
          discount > 0
              ? 'Loan closed · ${inr(result.payment.amount)} received, ${inr(discount)} discount'
              : 'Loan closed · ${inr(result.payment.amount)} received',
        ),
      ),
    );
  }

  /// Correct a mistake (owner, 18 Dec 2026): the Give loan form, filled in.
  /// The server refuses once any payment or penalty change is on the loan.
  Future<void> _correct(BuildContext context, LoanPreview loan) async {
    final cubit = context.read<LoanDetailsCubit>();
    final corrected = await CreateLoanPage.correct(context, loan);
    if (corrected != null) cubit.replaced(corrected);
  }

  Future<void> _cancel(BuildContext context, LoanPreview loan) async {
    final cubit = context.read<LoanDetailsCubit>();
    final messenger = ScaffoldMessenger.of(context);
    final cancelled = await CancelLoanDialog.show(context, loan);
    if (cancelled == null) return;
    cubit.replaced(cancelled);
    messenger.showSnackBar(
      SnackBar(content: Text('${loan.loanNumber ?? 'Loan'} cancelled')),
    );
  }

  @override
  Widget build(BuildContext context) {
    final l = loan;
    return Container(
      decoration: const BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        4,
        MediaQuery.paddingOf(context).top + 4,
        20,
        22,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: () => Navigator.maybePop(context),
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      l.borrowerName ?? 'Loan',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 19,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    Text(
                      [?l.loanNumber, loanKindLabel(l)].join(' · '),
                      style: const TextStyle(
                        fontSize: 13,
                        color: AppColors.onNavyMuted,
                      ),
                    ),
                    if (l.purposeLine != null)
                      Text(
                        l.purposeLine!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                          color: Colors.white,
                        ),
                      ),
                  ],
                ),
              ),
              if (l.id != null && l.status != LoanStatus.cancelled)
                PopupMenuButton<String>(
                  tooltip: 'More',
                  icon: const Icon(
                    Icons.more_vert_rounded,
                    color: Colors.white,
                  ),
                  onSelected: (v) => switch (v) {
                    'statement' => StatementSheet.forLoan(context, l.id!),
                    'settle' => _settle(context, l),
                    'correct' => _correct(context, l),
                    _ => _cancel(context, l),
                  },
                  itemBuilder: (_) => [
                    const PopupMenuItem(
                      value: 'statement',
                      child: ListTile(
                        leading: Icon(
                          Icons.description_outlined,
                          color: AppColors.primary,
                        ),
                        title: Text('Share statement'),
                        subtitle: Text('Paid, left, EMIs, interest, penalty'),
                        contentPadding: EdgeInsets.zero,
                      ),
                    ),
                    // Nothing paid yet: the loan can still be corrected.
                    if (l.status == LoanStatus.active &&
                        l.kind != LoanKind.byaj &&
                        l.paidCount == 0 &&
                        l.paidTotal == 0)
                      const PopupMenuItem(
                        value: 'correct',
                        child: ListTile(
                          leading: Icon(
                            Icons.edit_note_rounded,
                            color: AppColors.primary,
                          ),
                          title: Text('Correct loan'),
                          subtitle: Text('Fix a mistake, before any payment'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    if (l.status == LoanStatus.active) ...const [
                      PopupMenuItem(
                        value: 'settle',
                        child: ListTile(
                          leading: Icon(
                            Icons.task_alt_rounded,
                            color: AppColors.success,
                          ),
                          title: Text('Settle loan early'),
                          subtitle: Text(
                            'Close it now, with an optional discount',
                          ),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                      PopupMenuItem(
                        value: 'cancel',
                        child: ListTile(
                          leading: Icon(
                            Icons.block_rounded,
                            color: AppColors.danger,
                          ),
                          title: Text('Cancel loan'),
                          subtitle: Text('Entered by mistake, no payment yet'),
                          contentPadding: EdgeInsets.zero,
                        ),
                      ),
                    ],
                  ],
                ),
            ],
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 18, 0, 0),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  switch (l.status) {
                    LoanStatus.closed => 'Loan closed',
                    LoanStatus.cancelled => 'Loan cancelled',
                    LoanStatus.active => 'Still to collect',
                  },
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.onNavyMuted,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  inr(l.totalOutstanding),
                  style: const TextStyle(
                    fontSize: 32,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.5,
                  ),
                ),
                // Kishte and penalty apart (owner, 6 Dec 2026).
                if (l.status == LoanStatus.active && l.penaltyLeft > 0) ...[
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 8,
                    runSpacing: 6,
                    children: [
                      _HeaderPill(
                        text: l.onlyPenaltyLeft
                            ? '${emiWord(l, plural: true)} all paid'
                            : '${l.kind == LoanKind.byaj ? 'Loan' : emiWord(l, plural: true)} ${inr(l.kishteLeft + l.pendingCharges)}',
                        color: Colors.white,
                      ),
                      _HeaderPill(
                        text: 'Penalty ${inr(l.penaltyLeft)}',
                        color: const Color(0xFFFCA5A5),
                      ),
                    ],
                  ),
                ],
                const SizedBox(height: 4),
                Text(
                  'Given ${inr(l.payout)} on ${AppTheme.date(l.givenOn)}',
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.onNavyMuted,
                  ),
                ),
                const SizedBox(height: 14),
                RepaidBar(percent: l.percentRepaid, light: true),
                if (l.kind != LoanKind.byaj && l.installmentCount > 0) ...[
                  const SizedBox(height: 6),
                  Text(
                    '${inr(l.paidTotal)} paid · ${l.paidCount} of ${l.installmentCount} ${emiWord(l, plural: true)}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens a kisht; a penalty change made there updates this page.
Future<void> openKisht(
  BuildContext context,
  LoanPreview loan,
  LoanInstallment k,
) async {
  final cubit = context.read<LoanDetailsCubit>();
  final updated = await KishtSheet.show(context, loan, k);
  if (updated != null) cubit.replaced(updated);
}

/// Colour of a kisht everywhere on this page.
(Color, Color) kishtColors(KishtStatus s) => switch (s) {
  KishtStatus.paid => (AppColors.success, AppColors.successSoft),
  KishtStatus.overdue => (AppColors.danger, AppColors.dangerSoft),
  KishtStatus.due => (AppColors.byaj, AppColors.byajSoft),
  KishtStatus.upcoming ||
  KishtStatus.cancelled => (AppColors.textSecondary, AppColors.surfaceMuted),
};

/// All kishte as small date chips (late ones red), scrolled to the next one.
class _KishtStrip extends StatefulWidget {
  const _KishtStrip({required this.loan});

  final LoanPreview loan;

  @override
  State<_KishtStrip> createState() => _KishtStripState();
}

class _KishtStripState extends State<_KishtStrip> {
  static const chipWidth = 64.0;
  late final ScrollController _scroll;

  @override
  void initState() {
    super.initState();
    final kishte = widget.loan.installments;
    final firstOpen = kishte.indexWhere((k) => k.status != KishtStatus.paid);
    // Start near the first unpaid kisht so the useful part is visible.
    final start = (firstOpen < 0 ? kishte.length - 1 : firstOpen) - 1;
    _scroll = ScrollController(
      initialScrollOffset: (start < 0 ? 0 : start) * (chipWidth + 8),
    );
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final loan = widget.loan;
    final kishte = loan.installments;
    return SizedBox(
      height: 78,
      child: ListView.separated(
        scrollDirection: Axis.horizontal,
        controller: _scroll,
        itemCount: kishte.length,
        separatorBuilder: (_, _) => const SizedBox(width: 8),
        itemBuilder: (context, i) {
          final k = kishte[i];
          final (fg, bg) = kishtColors(k.status);
          return Semantics(
            button: true,
            label: 'EMI ${k.no}, ${AppTheme.date(k.dueOn)}, ${k.status.name}',
            child: InkWell(
              borderRadius: BorderRadius.circular(16),
              onTap: () => openKisht(context, loan, k),
              child: Container(
                width: chipWidth,
                decoration: BoxDecoration(
                  color: bg,
                  borderRadius: BorderRadius.circular(16),
                  border: k.status == KishtStatus.due
                      ? Border.all(color: fg, width: 1.5)
                      : null,
                ),
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Text(
                      '#${k.no}',
                      style: TextStyle(
                        fontSize: 11,
                        fontWeight: FontWeight.w700,
                        color: fg,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      shortDate(k.dueOn),
                      style: const TextStyle(
                        fontSize: 12.5,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Icon(
                      switch (k.status) {
                        KishtStatus.paid => Icons.check_circle_rounded,
                        KishtStatus.overdue => Icons.error_rounded,
                        KishtStatus.due => Icons.today_rounded,
                        KishtStatus.upcoming =>
                          Icons.radio_button_unchecked_rounded,
                        KishtStatus.cancelled => Icons.block_rounded,
                      },
                      size: 14,
                      color: fg,
                    ),
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textSecondary,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 8),
          ...children,
        ],
      ),
    );
  }
}

class _KishteList extends StatefulWidget {
  const _KishteList({required this.loan});

  final LoanPreview loan;

  @override
  State<_KishteList> createState() => _KishteListState();
}

class _KishteListState extends State<_KishteList> {
  static const _shownAtFirst = 8;
  bool _all = false;

  @override
  Widget build(BuildContext context) {
    final kishte = widget.loan.installments;
    final shown = _all ? kishte : kishte.take(_shownAtFirst);
    return _Card(
      title: '${emiWord(widget.loan, plural: true)} (${kishte.length})',
      children: [
        for (final k in shown)
          InkWell(
            onTap: () => openKisht(context, widget.loan, k),
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                children: [
                  Container(
                    width: 8,
                    height: 8,
                    decoration: BoxDecoration(
                      color: kishtColors(k.status).$1,
                      shape: BoxShape.circle,
                    ),
                  ),
                  const SizedBox(width: 10),
                  SizedBox(
                    width: 30,
                    child: Text(
                      '${k.no}',
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      AppTheme.date(k.dueOn),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                  Text(
                    inr(k.status == KishtStatus.paid ? k.total : k.due),
                    style: TextStyle(
                      fontWeight: FontWeight.w800,
                      color: k.status == KishtStatus.overdue
                          ? AppColors.danger
                          : AppColors.textPrimary,
                      decoration: k.status == KishtStatus.paid
                          ? TextDecoration.lineThrough
                          : null,
                    ),
                  ),
                ],
              ),
            ),
          ),
        if (kishte.length > _shownAtFirst)
          TextButton(
            onPressed: () => setState(() => _all = !_all),
            child: Text(
              _all ? 'Show less' : 'Show all ${kishte.length} EMIs',
            ),
          ),
      ],
    );
  }
}

class _ByajCard extends StatelessWidget {
  const _ByajCard({required this.loan});

  final LoanPreview loan;

  @override
  Widget build(BuildContext context) {
    final l = loan;
    return _Card(
      title: 'BYAJ',
      children: [
        AmountLine(
          label: 'Principal still out',
          value: inr(l.principalOutstanding),
        ),
        AmountLine(
          label: 'Byaj so far (not paid)',
          value: inr(l.interestAccrued),
          valueColor: AppColors.byaj,
        ),
        AmountLine(label: 'Byaj every month', value: inr(l.monthlyInterest)),
        if (l.nextByajDueOn != null)
          AmountLine(
            label: 'Next byaj date',
            value: AppTheme.date(l.nextByajDueOn!),
          ),
        if (l.byajPenaltyTotal > 0) ...[
          AmountLine(
            label: l.byajLateMonths > 0
                ? 'Penalty (${l.byajLateMonths} late ${l.byajLateMonths == 1 ? 'month' : 'months'})'
                : 'Penalty',
            value: inr(l.byajPenaltyTotal),
            valueColor: AppColors.danger,
          ),
          if (l.byajPenaltyWaived > 0)
            AmountLine(
              label: 'Penalty waived',
              value: '− ${inr(l.byajPenaltyWaived)}',
              valueColor: AppColors.success,
            ),
          AmountLine(label: 'Penalty to collect', value: inr(l.byajPenaltyDue)),
        ],
        if (l.status == LoanStatus.active && l.id != null)
          Padding(
            padding: const EdgeInsets.only(top: 6),
            child: Row(
              children: [
                TextButton.icon(
                  onPressed: () => _change(context, PenaltyAction.add),
                  style: TextButton.styleFrom(
                    foregroundColor: AppColors.danger,
                    minimumSize: const Size(0, 36),
                  ),
                  icon: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Add penalty'),
                ),
                if (l.byajPenaltyDue > 0)
                  TextButton.icon(
                    onPressed: () => _change(context, PenaltyAction.waive),
                    style: TextButton.styleFrom(
                      foregroundColor: AppColors.success,
                      minimumSize: const Size(0, 36),
                    ),
                    icon: const Icon(Icons.money_off_rounded, size: 18),
                    label: const Text('Waive penalty'),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  Future<void> _change(BuildContext context, PenaltyAction action) async {
    final cubit = context.read<LoanDetailsCubit>();
    final updated = await PenaltyDialog.show(
      context,
      loanId: loan.id!,
      action: action,
      maxWaive: action == PenaltyAction.waive ? loan.byajPenaltyDue : null,
    );
    if (updated != null) cubit.replaced(updated);
  }
}

class _TermsCard extends StatelessWidget {
  const _TermsCard({required this.loan});

  final LoanPreview loan;

  @override
  Widget build(BuildContext context) {
    final l = loan;
    final byaj = l.kind == LoanKind.byaj;
    return _Card(
      title: 'LOAN DETAILS',
      children: [
        AmountLine(label: 'Loan amount', value: inr(l.principal)),
        AmountLine(label: 'Given on', value: AppTheme.date(l.givenOn)),
        AmountLine(label: 'Assigned to', value: l.assignedToLabel),
        AmountLine(label: 'Interest', value: l.interestText),
        if (l.interestMode != 'none' && l.interestMethod != null)
          AmountLine(
            label: byaj ? 'Byaj on' : 'Interest type',
            value: byaj
                ? (l.interestMethod == 'flat'
                      ? 'Full loan amount'
                      : 'Principal still left')
                : (l.interestMethod == 'flat' ? 'Flat' : 'Reducing'),
          ),
        if (!byaj) ...[
          AmountLine(
            label: 'Total interest',
            value: inr(l.interestTotal),
            valueColor: AppColors.byaj,
          ),
          if (l.installmentCount > 1)
            AmountLine(
              label: 'EMI',
              value: '${inr(l.installmentAmount)} × ${l.installmentCount}',
            ),
          if (l.firstDueGraceText != null)
            AmountLine(label: 'Grace period', value: l.firstDueGraceText!),
          if (l.lastDueOn != null)
            AmountLine(label: 'Last ${emiWord(l)}', value: AppTheme.date(l.lastDueOn!)),
        ],
        for (final c in l.charges)
          AmountLine(
            label: c.percent == null
                ? c.name
                : '${c.name} (${plainNumber(c.percent)}%)',
            value: inr(c.amount),
          ),
        if (l.pendingCharges > 0)
          AmountLine(
            label: 'Charges still to collect',
            value: inr(l.pendingCharges),
          ),
        AmountLine(label: 'Given in hand', value: inr(l.payout)),
        AmountLine(
          label: 'Penalty if late',
          value: l.penaltyAmount > 0
              ? '${inr(l.penaltyAmount)} once${l.graceDays > 0 ? ' · after ${l.graceDays} days' : ''}'
              : 'None',
        ),
        if ((l.note ?? '').isNotEmpty) ...[
          const Divider(height: 18),
          Text(l.note!, style: const TextStyle(color: AppColors.textSecondary)),
        ],
      ],
    );
  }
}

/// A small label on the navy header ("Kishte ₹X", "Penalty ₹Y").
class _HeaderPill extends StatelessWidget {
  const _HeaderPill({required this.text, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 12.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}
