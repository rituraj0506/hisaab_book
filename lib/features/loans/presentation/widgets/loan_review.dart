import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/loan_draft.dart';
import '../../data/models/loan_preview.dart';
import '../cubits/create_loan_cubit.dart';
import 'loan_form_widgets.dart';

/// Everything about the loan before it is saved for good.
class LoanReview extends StatefulWidget {
  const LoanReview({super.key});

  @override
  State<LoanReview> createState() => _LoanReviewState();
}

class _LoanReviewState extends State<LoanReview> {
  static const _shownAtFirst = 6;
  bool _allKishte = false;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CreateLoanCubit>();
    final state = context.watch<CreateLoanCubit>().state;
    final p = state.preview;
    final d = state.draft;

    if (p == null) {
      return Padding(
        padding: const EdgeInsets.only(top: 60),
        child: state.previewStatus == PreviewStatus.failure
            ? Column(
                children: [
                  const Icon(
                    Icons.cloud_off_rounded,
                    size: 40,
                    color: AppColors.textMuted,
                  ),
                  const SizedBox(height: 10),
                  Text(
                    state.previewError ?? 'Could not work out the numbers',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 12),
                  OutlinedButton(
                    onPressed: cubit.retryPreview,
                    style: OutlinedButton.styleFrom(
                      minimumSize: const Size(0, 44),
                    ),
                    child: const Text('Try again'),
                  ),
                ],
              )
            : const Center(child: CircularProgressIndicator()),
      );
    }

    final kishte = p.installments;
    final visible = _allKishte ? kishte : kishte.take(_shownAtFirst).toList();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _Hero(
          preview: p,
          borrower: state.borrower?.name ?? '',
          loanNumber: d.loanNumber,
        ),
        // Same vehicle / chassis number on another open loan: tell, do not stop.
        for (final w in p.warnings) ...[
          const SizedBox(height: 12),
          InfoNote.warning(text: w.message),
        ],
        if (d.dealerChosen ||
            d.purpose != null ||
            d.vehicleNumber.trim().isNotEmpty ||
            d.chassisNumber.trim().isNotEmpty) ...[
          const SizedBox(height: 14),
          _Card(
            title: 'What for',
            onEdit: () => cubit.goTo(CreateLoanStep.loan),
            children: [
              AmountLine(label: 'Assigned to', value: p.assignedToLabel),
              if (p.purposeLabel != null)
                AmountLine(label: 'Purpose', value: p.purposeLabel!),
              if ((p.asset?.vehicleNumber ?? '').isNotEmpty)
                AmountLine(label: 'Vehicle number', value: p.asset!.vehicleNumber!)
              else if (d.purpose?.vehicle ?? false)
                const AmountLine(
                  label: 'Vehicle number',
                  value: 'Add later',
                  valueColor: AppColors.byaj,
                ),
              if ((p.asset?.chassisNumber ?? '').isNotEmpty)
                AmountLine(label: 'Chassis number', value: p.asset!.chassisNumber!),
              if ((p.asset?.details ?? '').isNotEmpty)
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: Text(
                    p.asset!.details!,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 14),
        _Card(
          title: 'Repayment',
          onEdit: () => cubit.goTo(CreateLoanStep.repayment),
          children: [
            ..._repaymentLines(p, d),
            if (p.penaltyAmount > 0)
              AmountLine(
                label: p.graceDays > 0
                    ? 'Penalty if late (after ${p.graceDays} days)'
                    : 'Penalty if late',
                value: '${inr(p.penaltyAmount)} once',
                valueColor: AppColors.danger,
              ),
          ],
        ),
        const SizedBox(height: 12),
        _Card(
          title: 'Money',
          onEdit: () => cubit.goTo(CreateLoanStep.charges),
          children: [
            AmountLine(label: 'Loan amount', value: inr(p.principal)),
            if (p.kind != LoanKind.byaj)
              AmountLine(
                label: p.upfrontInterest > 0
                    ? 'Interest (taken at payout)'
                    : 'Total interest',
                value: inr(p.interestTotal),
                valueColor: AppColors.byaj,
              ),
            for (final c in p.charges)
              AmountLine(
                label: c.percent == null
                    ? c.name
                    : '${c.name} (${plainNumber(c.percent)}%)',
                value: inr(c.amount),
              ),
            if (p.pendingCharges > 0)
              const Text(
                'Charges will be collected separately.',
                style: TextStyle(fontSize: 12, color: AppColors.textMuted),
              ),
            const Divider(height: 18),
            AmountLine(
              label: 'Borrower gets in hand',
              value: inr(p.payout),
              strong: true,
            ),
            if (p.kind != LoanKind.byaj)
              AmountLine(
                label: 'Borrower pays back',
                value: inr(p.totalToCollect),
                strong: true,
                valueColor: AppColors.primary,
              ),
          ],
        ),
        if (kishte.length > 1) ...[
          const SizedBox(height: 12),
          _Card(
            title: 'All EMIs (${kishte.length})',
            children: [
              const _KishtHeader(),
              for (final k in visible) _KishtRow(k: k),
              if (kishte.length > _shownAtFirst)
                TextButton(
                  onPressed: () => setState(() => _allKishte = !_allKishte),
                  child: Text(
                    _allKishte
                        ? 'Show less'
                        : 'Show all ${kishte.length} EMIs',
                  ),
                ),
            ],
          ),
        ],
        const SizedBox(height: 12),
        const InfoNote.warning(
          text:
              'Check carefully: a saved loan\'s amounts cannot be edited or deleted. '
              'A wrong entry can only be cancelled before its first payment. '
              'Purpose and vehicle numbers can be added or changed later.',
        ),
      ],
    );
  }

  List<Widget> _repaymentLines(LoanPreview p, LoanDraft d) {
    switch (p.kind) {
      case LoanKind.byaj:
        return [
          AmountLine(label: 'Byaj every month', value: inr(p.monthlyInterest)),
          if (p.nextByajDueOn != null)
            AmountLine(
              label: 'First byaj on',
              value: AppTheme.date(p.nextByajDueOn!),
            ),
        ];
      case LoanKind.oneTime:
        return [
          AmountLine(
            label: 'Pay back on ${AppTheme.date(p.lastDueOn!)}',
            value: inr(p.installmentAmount),
            strong: true,
          ),
          AmountLine(label: 'Loan length', value: p.closesInText),
        ];
      case LoanKind.emi:
        final freq = switch (d.frequency) {
          Frequency.daily => 'daily',
          Frequency.weekly => 'weekly',
          Frequency.monthly => 'monthly',
        };
        return [
          AmountLine(
            label: '${p.installmentCount} $freq EMIs of',
            value: inr(p.installmentAmount),
            strong: true,
          ),
          if (p.lastInstallmentAmount != p.installmentAmount)
            AmountLine(
              label: 'Last EMI (leftover paise)',
              value: inr(p.lastInstallmentAmount),
            ),
          AmountLine(label: 'First EMI', value: AppTheme.date(p.firstDueOn!)),
          if (p.firstDueGraceText != null)
            AmountLine(label: 'Grace period', value: p.firstDueGraceText!),
          AmountLine(label: 'Last EMI', value: AppTheme.date(p.lastDueOn!)),
          AmountLine(label: 'Closes in', value: p.closesInText),
        ];
    }
  }
}

class _Hero extends StatelessWidget {
  const _Hero({
    required this.preview,
    required this.borrower,
    required this.loanNumber,
  });

  final LoanPreview preview;
  final String borrower;
  final String loanNumber;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 18, 18, 16),
      decoration: BoxDecoration(
        gradient: const LinearGradient(
          colors: [AppColors.navy, AppColors.primaryDark],
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
        ),
        borderRadius: BorderRadius.circular(22),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Give in hand',
            style: TextStyle(fontSize: 13, color: AppColors.onNavyMuted),
          ),
          const SizedBox(height: 4),
          Text(
            inr(preview.payout),
            style: const TextStyle(
              fontSize: 32,
              fontWeight: FontWeight.w800,
              color: Colors.white,
              letterSpacing: -0.5,
            ),
          ),
          const SizedBox(height: 10),
          Text(
            [
              borrower,
              if (loanNumber.trim().isNotEmpty) loanNumber.trim(),
              AppTheme.date(preview.givenOn),
            ].join('  ·  '),
            style: const TextStyle(fontSize: 13, color: AppColors.onNavyMuted),
          ),
        ],
      ),
    );
  }
}

class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children, this.onEdit});

  final String title;
  final List<Widget> children;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title.toUpperCase(),
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w800,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.3,
                  ),
                ),
              ),
              if (onEdit != null)
                TextButton(
                  onPressed: onEdit,
                  style: TextButton.styleFrom(minimumSize: const Size(0, 36)),
                  child: const Text('Edit'),
                ),
            ],
          ),
          ...children,
        ],
      ),
    );
  }
}

const _kishtStyle = TextStyle(fontSize: 13, color: AppColors.textSecondary);

class _KishtHeader extends StatelessWidget {
  const _KishtHeader();

  @override
  Widget build(BuildContext context) {
    const s = TextStyle(
      fontSize: 11.5,
      fontWeight: FontWeight.w700,
      color: AppColors.textMuted,
    );
    return const Padding(
      padding: EdgeInsets.only(bottom: 4),
      child: Row(
        children: [
          SizedBox(width: 28, child: Text('#', style: s)),
          Expanded(flex: 3, child: Text('DATE', style: s)),
          Expanded(
            flex: 3,
            child: Text('INTEREST', style: s, textAlign: TextAlign.right),
          ),
          Expanded(
            flex: 3,
            child: Text('EMI', style: s, textAlign: TextAlign.right),
          ),
        ],
      ),
    );
  }
}

class _KishtRow extends StatelessWidget {
  const _KishtRow({required this.k});

  final LoanInstallment k;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        children: [
          SizedBox(width: 28, child: Text('${k.no}', style: _kishtStyle)),
          Expanded(
            flex: 3,
            child: Text(AppTheme.date(k.dueOn), style: _kishtStyle),
          ),
          Expanded(
            flex: 3,
            child: Text(
              inr(k.interest),
              style: _kishtStyle,
              textAlign: TextAlign.right,
            ),
          ),
          Expanded(
            flex: 3,
            child: Text(
              inr(k.total),
              textAlign: TextAlign.right,
              style: const TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: AppColors.textPrimary,
              ),
            ),
          ),
        ],
      ),
    );
  }
}
