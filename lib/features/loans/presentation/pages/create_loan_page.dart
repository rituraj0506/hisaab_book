import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../borrowers/data/models/borrower_model.dart';
import '../../data/models/loan_draft.dart';
import '../../data/models/loan_preview.dart';
import '../cubits/create_loan_cubit.dart';
import '../widgets/borrower_picker_sheet.dart';
import '../widgets/loan_form_widgets.dart';
import '../widgets/loan_review.dart';
import '../widgets/loan_steps.dart';

/// "Give loan": Loan → Interest → Charges → Repayment → Review → Save.
/// Every number comes from the server (POST /loans/preview), so what is shown
/// is exactly what gets saved.
class CreateLoanPage extends StatefulWidget {
  const CreateLoanPage({super.key});

  /// Opens the form (optionally for [borrower]). Returns the saved loan and
  /// shows "Loan-12 saved", or null if closed without saving.
  static Future<LoanPreview?> open(
    BuildContext context, {
    BorrowerModel? borrower,
  }) async {
    final messenger = ScaffoldMessenger.of(context);
    // App routes are MaterialPageRoute<dynamic>: push untyped, then cast.
    final saved = await Navigator.of(
      context,
    ).pushNamed(AppRoutes.createLoan, arguments: borrower) as LoanPreview?;
    if (saved != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: AppColors.success,
            content: Text(
              '${saved.loanNumber ?? 'Loan'} saved · ${inr(saved.payout)} given',
            ),
          ),
        );
    }
    return saved;
  }

  /// Opens the form filled from [loan] to correct it (only before any
  /// payment). Returns the corrected loan, or null if closed without saving.
  static Future<LoanPreview?> correct(
    BuildContext context,
    LoanPreview loan,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    final saved = await Navigator.of(
      context,
    ).pushNamed(AppRoutes.createLoan, arguments: loan) as LoanPreview?;
    if (saved != null) {
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            backgroundColor: AppColors.success,
            content: Text('${saved.loanNumber ?? 'Loan'} corrected'),
          ),
        );
    }
    return saved;
  }

  @override
  State<CreateLoanPage> createState() => _CreateLoanPageState();
}

class _CreateLoanPageState extends State<CreateLoanPage> {
  final _c = LoanFormControllers();
  final _scroll = ScrollController();
  late final CreateLoanCubit _cubit;
  bool _settingPenaltyFromPercent = false;
  CreateLoanStep _shownStep = CreateLoanStep.loan;

  @override
  void initState() {
    super.initState();
    _cubit = context.read<CreateLoanCubit>();
    final d = _cubit.state.draft;
    _c.loanNumber.text = d.loanNumber;
    if (_cubit.correcting != null) _fillFrom(d);

    _c.amount.addListener(
      () => _cubit.update(
        (x) => x.copyWith(principal: parseAmount(_c.amount.text)),
      ),
    );
    _c.loanNumber.addListener(
      () => _cubit.update((x) => x.copyWith(loanNumber: _c.loanNumber.text)),
    );
    _c.note.addListener(
      () => _cubit.update((x) => x.copyWith(note: _c.note.text)),
    );
    _c.dealerName.addListener(
      () => _cubit.update((x) => x.copyWith(dealerName: _c.dealerName.text)),
    );
    _c.purposeOther.addListener(
      () => _cubit.update((x) => x.copyWith(purposeOther: _c.purposeOther.text)),
    );
    _c.vehicleNumber.addListener(
      () => _cubit.update((x) => x.copyWith(vehicleNumber: _c.vehicleNumber.text)),
    );
    _c.chassisNumber.addListener(
      () => _cubit.update((x) => x.copyWith(chassisNumber: _c.chassisNumber.text)),
    );
    _c.assetDetails.addListener(
      () => _cubit.update((x) => x.copyWith(assetDetails: _c.assetDetails.text)),
    );
    _c.rate.addListener(
      () => _cubit.update(
        (x) => x.copyWith(ratePercent: parseAmount(_c.rate.text)),
      ),
    );
    _c.interestAmount.addListener(
      () => _cubit.update(
        (x) => x.copyWith(interestAmount: parseAmount(_c.interestAmount.text)),
      ),
    );
    _c.count.addListener(
      () =>
          _cubit.update((x) => x.copyWith(count: int.tryParse(_c.count.text))),
    );
    _c.penalty.addListener(() {
      final amount = parseAmount(_c.penalty.text) ?? 0;
      _cubit.update((x) => x.copyWith(penaltyAmount: amount));
      if (!_settingPenaltyFromPercent) {
        final principal = _cubit.state.draft.principal ?? 0;
        _c.penaltyPercent.text = principal > 0 && amount > 0
            ? plainNumber(
                double.parse((amount * 100 / principal).toStringAsFixed(2)),
              )
            : '';
      }
    });
    _c.grace.addListener(
      () => _cubit.update(
        (x) => x.copyWith(graceDays: int.tryParse(_c.grace.text) ?? 0),
      ),
    );
  }

  /// Correcting a loan: put its saved values in the boxes (before the
  /// listeners, so nothing is sent twice).
  void _fillFrom(LoanDraft d) {
    String n(num? v) => plainNumber(v);
    _c.amount.text = n(d.principal);
    _c.note.text = d.note;
    _c.dealerName.text = d.dealerName;
    _c.purposeOther.text = d.purposeOther;
    _c.vehicleNumber.text = d.vehicleNumber;
    _c.chassisNumber.text = d.chassisNumber;
    _c.assetDetails.text = d.assetDetails;
    _c.rate.text = n(d.ratePercent);
    _c.interestAmount.text = n(d.interestAmount);
    _c.count.text = d.count?.toString() ?? '';
    _c.penalty.text = d.penaltyAmount > 0 ? n(d.penaltyAmount) : '';
    final principal = d.principal ?? 0;
    _c.penaltyPercent.text = principal > 0 && d.penaltyAmount > 0
        ? n(double.parse((d.penaltyAmount * 100 / principal).toStringAsFixed(2)))
        : '';
    _c.grace.text = d.graceDays > 0 ? '${d.graceDays}' : '';
    for (final c in d.charges) {
      _c.addCharge(c.name);
      _c.chargeValues.last.text = n(c.isPercent ? c.percent : c.amount);
      _c.chargeNames.last.addListener(_syncCharges);
      _c.chargeValues.last.addListener(_syncCharges);
    }
  }

  @override
  void dispose() {
    _c.dispose();
    _scroll.dispose();
    super.dispose();
  }

  // --- penalty % helper (like FreeBird: % of the loan amount) -------------
  void _penaltyFromPercent(String text) {
    final pct = parseAmount(text);
    final principal = _cubit.state.draft.principal ?? 0;
    _settingPenaltyFromPercent = true;
    _c.penalty.text = pct == null || principal <= 0
        ? ''
        : plainNumber(double.parse((principal * pct / 100).toStringAsFixed(2)));
    _settingPenaltyFromPercent = false;
  }

  // --- charges -------------------------------------------------------------
  void _syncCharges() {
    final charges = [
      for (var i = 0; i < _c.chargeNames.length; i++)
        _chargeFrom(i, _cubit.state.draft.charges[i].isPercent),
    ];
    _cubit.update((x) => x.copyWith(charges: charges));
  }

  LoanCharge _chargeFrom(int i, bool percent) {
    final value = parseAmount(_c.chargeValues[i].text);
    return LoanCharge(
      name: _c.chargeNames[i].text,
      amount: percent ? null : value,
      percent: percent ? value : null,
      isPercent: percent,
    );
  }

  void _addCharge(String name) {
    setState(() => _c.addCharge(name));
    final i = _c.chargeNames.length - 1;
    _c.chargeNames[i].addListener(_syncCharges);
    _c.chargeValues[i].addListener(_syncCharges);
    _cubit.update(
      (x) => x.copyWith(
        charges: [
          ...x.charges,
          LoanCharge(name: name),
        ],
      ),
    );
  }

  void _removeCharge(int i) {
    setState(() => _c.removeCharge(i));
    _cubit.update((x) => x.copyWith(charges: [...x.charges]..removeAt(i)));
  }

  void _toggleChargeUnit(int i) {
    final charges = [..._cubit.state.draft.charges];
    charges[i] = _chargeFrom(i, !charges[i].isPercent);
    _cubit.update((x) => x.copyWith(charges: charges));
  }

  Future<void> _pickBorrower() async {
    if (_cubit.correcting != null) return; // a loan's borrower never changes
    final b = await BorrowerPickerSheet.show(context);
    if (b != null) _cubit.selectBorrower(b);
  }

  void _scrollTop() {
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  Future<void> _leave() async {
    final d = _cubit.state.draft;
    final typed =
        (d.principal ?? 0) > 0 || d.ratePercent != null || d.count != null;
    if (!typed) {
      Navigator.of(context).pop();
      return;
    }
    final discard = await showDialog<bool>(
      context: context,
      builder: (c) => AlertDialog(
        title: const Text('Leave without saving?'),
        content: const Text('What you typed for this loan will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(c, false),
            child: const Text('Keep editing'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(c, true),
            child: const Text('Leave'),
          ),
        ],
      ),
    );
    if (discard == true && mounted) Navigator.of(context).pop();
  }

  void _onBack() {
    if (_cubit.state.busy) return;
    if (_cubit.back()) {
      _scrollTop();
    } else {
      _leave();
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<CreateLoanCubit, CreateLoanState>(
      listenWhen: (a, b) =>
          a.step != b.step ||
          a.saveStatus != b.saveStatus ||
          a.draft.loanNumber != b.draft.loanNumber,
      listener: (context, state) {
        if (state.saveStatus == SaveStatus.saved && state.saved != null) {
          Navigator.of(context).pop(state.saved);
          return;
        }
        // The suggested "Loan-13" arrives after the page opened.
        if (_c.loanNumber.text != state.draft.loanNumber) {
          _c.loanNumber.text = state.draft.loanNumber;
        }
        if (state.step != _shownStep) {
          _shownStep = state.step;
          _scrollTop();
        }
      },
      builder: (context, state) {
        final body = switch (state.step) {
          CreateLoanStep.loan => LoanBasicsStep(
            controllers: _c,
            onPickBorrower: _pickBorrower,
          ),
          CreateLoanStep.interest => LoanInterestStep(controllers: _c),
          CreateLoanStep.charges => LoanChargesStep(
            controllers: _c,
            onAddCharge: _addCharge,
            onRemoveCharge: _removeCharge,
            onToggleUnit: _toggleChargeUnit,
          ),
          CreateLoanStep.repayment => LoanRepaymentStep(
            controllers: _c,
            onPenaltyPercent: _penaltyFromPercent,
          ),
          CreateLoanStep.review => const LoanReview(),
        };
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) _onBack();
          },
          child: Scaffold(
            backgroundColor: AppColors.background,
            body: Column(
              children: [
                _Header(state: state, onBack: _onBack, onStep: _cubit.goTo),
                Expanded(
                  child: ListView(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                    children: [body],
                  ),
                ),
              ],
            ),
            bottomNavigationBar: _BottomBar(state: state, cubit: _cubit),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------

class _Header extends StatelessWidget {
  const _Header({
    required this.state,
    required this.onBack,
    required this.onStep,
  });

  final CreateLoanState state;
  final VoidCallback onBack;
  final ValueChanged<CreateLoanStep> onStep;

  static const _labels = ['Loan', 'Interest', 'Charges', 'Repayment'];

  @override
  Widget build(BuildContext context) {
    final review = state.step == CreateLoanStep.review;
    return Container(
      color: AppColors.navy,
      padding: EdgeInsets.fromLTRB(
        4,
        MediaQuery.paddingOf(context).top + 4,
        16,
        16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              IconButton(
                tooltip: 'Back',
                onPressed: onBack,
                icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
              ),
              const SizedBox(width: 4),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      context.read<CreateLoanCubit>().correcting != null
                          ? 'Correct ${context.read<CreateLoanCubit>().correcting!.loanNumber ?? 'loan'}'
                          : review
                          ? 'Review loan'
                          : 'Give loan',
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        color: Colors.white,
                      ),
                    ),
                    if (state.borrower != null)
                      Text(
                        state.borrower!.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          fontSize: 13,
                          color: AppColors.onNavyMuted,
                        ),
                      ),
                  ],
                ),
              ),
              if (state.borrower != null)
                CircleAvatar(
                  radius: 18,
                  backgroundColor: Colors.white.withValues(alpha: 0.15),
                  child: Text(
                    AppTheme.initials(state.borrower!.name),
                    style: const TextStyle(
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                      color: Colors.white,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 14),
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: Row(
              children: [
                for (var i = 0; i < _labels.length; i++) ...[
                  if (i > 0) const SizedBox(width: 6),
                  Expanded(
                    child: _StepPill(
                      number: i + 1,
                      label: _labels[i],
                      done: i < state.step.index,
                      current: i == state.step.index,
                      onTap: i < state.step.index
                          ? () => onStep(CreateLoanStep.values[i])
                          : null,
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

class _StepPill extends StatelessWidget {
  const _StepPill({
    required this.number,
    required this.label,
    required this.done,
    required this.current,
    this.onTap,
  });

  final int number;
  final String label;
  final bool done;
  final bool current;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final active = done || current;
    return Semantics(
      button: onTap != null,
      label: 'Step $number, $label${done ? ', done' : ''}',
      child: GestureDetector(
        onTap: onTap,
        behavior: HitTestBehavior.opaque,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            AnimatedContainer(
              duration: const Duration(milliseconds: 250),
              height: 4,
              decoration: BoxDecoration(
                color: active
                    ? Colors.white
                    : Colors.white.withValues(alpha: 0.2),
                borderRadius: BorderRadius.circular(99),
              ),
            ),
            const SizedBox(height: 6),
            Row(
              children: [
                if (done)
                  const Padding(
                    padding: EdgeInsets.only(right: 3),
                    child: Icon(
                      Icons.check_rounded,
                      size: 13,
                      color: Colors.white,
                    ),
                  ),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: 11.5,
                      fontWeight: current ? FontWeight.w800 : FontWeight.w600,
                      color: active ? Colors.white : AppColors.onNavyMuted,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

/// Live numbers + the main button.
class _BottomBar extends StatelessWidget {
  const _BottomBar({required this.state, required this.cubit});

  final CreateLoanState state;
  final CreateLoanCubit cubit;

  @override
  Widget build(BuildContext context) {
    final review = state.step == CreateLoanStep.review;
    final error = state.stepError ?? state.saveError;
    final label = switch (state.step) {
      CreateLoanStep.repayment => 'Review loan',
      CreateLoanStep.review =>
        cubit.correcting != null ? 'Save correction' : 'Save loan',
      _ => 'Next',
    };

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
        minimum: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (!review) _LiveSummary(state: state),
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      size: 18,
                      color: AppColors.danger,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error,
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.danger,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: state.busy || (review && !state.canSave)
                    ? null
                    : (review ? cubit.save : cubit.next),
                style: FilledButton.styleFrom(
                  backgroundColor: review
                      ? AppColors.success
                      : AppColors.primary,
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(16),
                  ),
                ),
                child: state.busy
                    ? const SizedBox(
                        width: 22,
                        height: 22,
                        child: CircularProgressIndicator(
                          strokeWidth: 2.5,
                          color: Colors.white,
                        ),
                      )
                    : Row(
                        mainAxisAlignment: MainAxisAlignment.center,
                        children: [
                          Text(
                            label,
                            style: const TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Icon(
                            review
                                ? Icons.check_rounded
                                : Icons.arrow_forward_rounded,
                            size: 20,
                          ),
                        ],
                      ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _LiveSummary extends StatelessWidget {
  const _LiveSummary({required this.state});

  final CreateLoanState state;

  @override
  Widget build(BuildContext context) {
    final p = state.preview;
    final Widget child;
    if (state.previewStatus == PreviewStatus.failure) {
      child = Text(
        state.previewError ?? 'Could not work out the numbers',
        style: const TextStyle(fontSize: 13, color: AppColors.danger),
      );
    } else if (p == null) {
      // What is still missing only matters on the last step; earlier it
      // would point at fields on a later step.
      final text = state.previewStatus == PreviewStatus.loading
          ? 'Working out the numbers…'
          : (state.step == CreateLoanStep.repayment
                ? state.draft.missing
                : null);
      if (text == null) return const SizedBox.shrink();
      child = Text(
        text,
        style: const TextStyle(fontSize: 13, color: AppColors.textMuted),
      );
    } else {
      final main = switch (p.kind) {
        LoanKind.emi =>
          'EMI ${inr(p.installmentAmount)} × ${p.installmentCount}',
        LoanKind.oneTime =>
          '${inr(p.installmentAmount)} on ${AppTheme.date(p.lastDueOn!)}',
        LoanKind.byaj => 'Byaj ${inr(p.monthlyInterest)} a month',
      };
      child = Row(
        children: [
          Expanded(
            child: Text(
              main,
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
            ),
          ),
          Text(
            'In hand ${inr(p.payout)}',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          if (state.previewStatus == PreviewStatus.loading)
            const Padding(
              padding: EdgeInsets.only(left: 8),
              child: SizedBox(
                width: 14,
                height: 14,
                child: CircularProgressIndicator(strokeWidth: 2),
              ),
            ),
        ],
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: AnimatedSwitcher(
        duration: const Duration(milliseconds: 150),
        child: child,
      ),
    );
  }
}
