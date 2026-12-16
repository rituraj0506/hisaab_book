import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../borrowers/presentation/widgets/borrower_form_section.dart';
import '../../data/models/loan_draft.dart';
import '../cubits/create_loan_cubit.dart';
import 'assigned_to_fields.dart';
import 'first_due_grace_choice.dart';
import 'loan_form_widgets.dart';
import 'loan_purpose_fields.dart';

/// Text controllers of the form, kept by the page so typing never jumps the
/// cursor when the state rebuilds.
class LoanFormControllers {
  final amount = TextEditingController();
  final loanNumber = TextEditingController();
  final note = TextEditingController();
  final rate = TextEditingController();
  final interestAmount = TextEditingController();
  final count = TextEditingController();
  final penalty = TextEditingController();
  final penaltyPercent = TextEditingController();
  final grace = TextEditingController();
  // Assigned to: a dealer typed under Other (owner, 16 Dec 2026).
  final dealerName = TextEditingController();
  // What the loan is for (owner, 11 Dec 2026).
  final purposeOther = TextEditingController();
  final vehicleNumber = TextEditingController();
  final chassisNumber = TextEditingController();
  final assetDetails = TextEditingController();
  final chargeNames = <TextEditingController>[];
  final chargeValues = <TextEditingController>[];

  void addCharge(String name) {
    chargeNames.add(TextEditingController(text: name));
    chargeValues.add(TextEditingController());
  }

  void removeCharge(int i) {
    chargeNames.removeAt(i).dispose();
    chargeValues.removeAt(i).dispose();
  }

  void dispose() {
    for (final c in [
      amount,
      loanNumber,
      note,
      rate,
      interestAmount,
      count,
      penalty,
      penaltyPercent,
      grace,
      dealerName,
      purposeOther,
      vehicleNumber,
      chassisNumber,
      assetDetails,
      ...chargeNames,
      ...chargeValues,
    ]) {
      c.dispose();
    }
  }
}

Future<DateTime?> _pickDate(
  BuildContext context, {
  required DateTime initial,
  required DateTime first,
  required DateTime last,
}) {
  DateTime clamp(DateTime d) =>
      d.isBefore(first) ? first : (d.isAfter(last) ? last : d);
  return showDatePicker(
    context: context,
    initialDate: clamp(initial),
    firstDate: first,
    lastDate: last,
  );
}

// ---------------------------------------------------------------------------
// Step 1: Loan
// ---------------------------------------------------------------------------

class LoanBasicsStep extends StatelessWidget {
  const LoanBasicsStep({
    super.key,
    required this.controllers,
    required this.onPickBorrower,
  });

  final LoanFormControllers controllers;
  final VoidCallback onPickBorrower;

  static const _kindHelp = {
    LoanKind.emi: 'Paid back in EMIs: daily, weekly or monthly.',
    LoanKind.oneTime: 'Paid back all at once on one date.',
  };

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CreateLoanCubit>();
    final state = context.watch<CreateLoanCubit>().state;
    final d = state.draft;
    final today = DateTime.now();

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _BorrowerCard(borrower: state.borrower?.name, onTap: onPickBorrower),
        const SizedBox(height: 14),
        BorrowerFormSection(
          icon: Icons.payments_rounded,
          color: AppColors.primary,
          title: 'Loan',
          subtitle: 'How much and how it is paid back',
          children: [
            const FieldLabel('Loan type'),
            // Owner, 5 Dec 2026: only EMI and One-time for new loans (Byaj confused
            // people). Old byaj loans still open and work as before.
            ChoiceRow<LoanKind>(
              options: const {
                LoanKind.emi: 'EMI',
                LoanKind.oneTime: 'One-time',
              },
              selected: d.kind,
              onSelected: (k) => cubit.update((x) => x.copyWith(kind: k)),
            ),
            const SizedBox(height: 6),
            Text(
              _kindHelp[d.kind]!,
              style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
            const SizedBox(height: 16),
            BorrowerField(
              controller: controllers.amount,
              label: 'Loan amount',
              required: true,
              prefixText: '₹ ',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: moneyFormatters,
              valid: (d.principal ?? 0) > 0,
            ),
            DateTile(
              label: 'Given on',
              value: d.givenOn,
              onTap: () async {
                final picked = await _pickDate(
                  context,
                  initial: d.givenOn,
                  first: DateTime(2000),
                  last: today,
                );
                if (picked != null) {
                  cubit.update((x) => x.copyWith(givenOn: picked));
                }
              },
            ),
            BorrowerField(
              controller: controllers.loanNumber,
              label: 'Loan number',
              icon: Icons.tag_rounded,
              helper: 'Given automatically. Change it only if you need to.',
            ),
            BorrowerField(
              controller: controllers.note,
              label: 'Note',
              hint: 'Anything to remember (optional)',
              icon: Icons.notes_rounded,
              maxLines: 3,
            ),
          ],
        ),
        const SizedBox(height: 14),
        BorrowerFormSection(
          icon: Icons.handshake_rounded,
          color: AppColors.primary,
          title: 'Assigned to',
          subtitle: 'Your own loan, or a dealer\'s (shown in reports)',
          children: [
            AssignedToFields(
              dealerChosen: d.dealerChosen,
              onDealerChosen: (v) =>
                  cubit.update((x) => x.copyWith(dealerChosen: v)),
              dealerName: controllers.dealerName,
            ),
          ],
        ),
        const SizedBox(height: 14),
        BorrowerFormSection(
          icon: Icons.electric_rickshaw_rounded,
          color: AppColors.byaj,
          title: 'What is the loan for?',
          subtitle: 'Shown on receipts and statements; search by vehicle number',
          children: [
            LoanPurposeFields(
              purpose: d.purpose,
              onPurpose: (p) => cubit.update((x) => x.copyWith(purpose: p)),
              purposeOther: controllers.purposeOther,
              vehicleNumber: controllers.vehicleNumber,
              chassisNumber: controllers.chassisNumber,
              details: controllers.assetDetails,
              problem: d.assetProblem,
            ),
          ],
        ),
      ],
    );
  }
}

class _BorrowerCard extends StatelessWidget {
  const _BorrowerCard({required this.borrower, required this.onTap});

  final String? borrower;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final chosen = borrower != null;
    return Material(
      color: chosen ? Colors.white : AppColors.primarySoft,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        borderRadius: BorderRadius.circular(18),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: chosen ? AppColors.primarySoft : Colors.white,
                child: chosen
                    ? Text(
                        AppTheme.initials(borrower!),
                        style: const TextStyle(
                          fontWeight: FontWeight.w800,
                          color: AppColors.primary,
                        ),
                      )
                    : const Icon(
                        Icons.person_search_rounded,
                        color: AppColors.primary,
                      ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      chosen
                          ? 'Giving loan to'
                          : 'Who are you giving the loan to?',
                      style: const TextStyle(
                        fontSize: 12,
                        color: AppColors.textMuted,
                      ),
                    ),
                    Text(
                      borrower ?? 'Choose borrower',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                  ],
                ),
              ),
              Text(
                chosen ? 'Change' : 'Choose',
                style: const TextStyle(
                  fontWeight: FontWeight.w700,
                  color: AppColors.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Step 2: Interest
// ---------------------------------------------------------------------------

class LoanInterestStep extends StatelessWidget {
  const LoanInterestStep({super.key, required this.controllers});

  final LoanFormControllers controllers;

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CreateLoanCubit>();
    final state = context.watch<CreateLoanCubit>().state;
    final d = state.draft;
    final byaj = d.kind == LoanKind.byaj;
    final p = state.preview;

    final rateField = BorrowerField(
      controller: controllers.rate,
      label: 'Interest rate',
      required: true,
      prefixText: '% ',
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      inputFormatters: moneyFormatters,
      valid: (d.ratePercent ?? 0) > 0,
    );

    if (byaj) {
      final monthly = p?.monthlyInterest;
      return BorrowerFormSection(
        icon: Icons.percent_rounded,
        color: AppColors.byaj,
        title: 'Byaj',
        subtitle: 'Counted day by day, due every month',
        children: [
          rateField,
          const FieldLabel('Rate is'),
          ChoiceRow<RatePer>(
            options: const {
              RatePer.month: 'per month',
              RatePer.year: 'per year',
            },
            selected: d.ratePer == RatePer.year ? RatePer.year : RatePer.month,
            onSelected: (r) => cubit.update((x) => x.copyWith(ratePer: r)),
          ),
          const SizedBox(height: 14),
          const FieldLabel('Byaj on'),
          ChoiceRow<InterestMethod>(
            options: const {
              InterestMethod.reducing: 'Principal still left',
              InterestMethod.flat: 'Full loan amount',
            },
            selected: d.method,
            onSelected: (m) => cubit.update((x) => x.copyWith(method: m)),
          ),
          const SizedBox(height: 14),
          if (monthly != null && monthly > 0)
            InfoNote(
              icon: Icons.calculate_rounded,
              text: 'Byaj: ${inr(monthly)} a month',
            ),
        ],
      );
    }

    final perOptions = {
      RatePer.loan: 'On loan amount',
      RatePer.month: 'per month',
      RatePer.year: 'per year',
      RatePer.week: 'per week',
    };

    return BorrowerFormSection(
      icon: Icons.percent_rounded,
      color: AppColors.byaj,
      title: 'Interest',
      subtitle: 'Rate, fixed amount or no interest',
      children: [
        SwitchRow(
          title: 'Add interest on this loan',
          value: d.interestMode != InterestMode.none,
          onChanged: (on) => cubit.update(
            (x) => x.copyWith(
              interestMode: on ? InterestMode.rate : InterestMode.none,
            ),
          ),
        ),
        if (d.interestMode != InterestMode.none) ...[
          const SizedBox(height: 6),
          ChoiceRow<InterestMode>(
            options: const {
              InterestMode.rate: 'Interest rate %',
              InterestMode.amount: 'Fixed amount ₹',
            },
            selected: d.interestMode,
            onSelected: (m) => cubit.update((x) => x.copyWith(interestMode: m)),
          ),
          const SizedBox(height: 14),
          if (d.interestMode == InterestMode.rate) ...[
            rateField,
            const FieldLabel('Rate is'),
            ChoiceRow<RatePer>(
              options: perOptions,
              selected: d.ratePer,
              onSelected: (r) => cubit.update((x) => x.copyWith(ratePer: r)),
            ),
            const SizedBox(height: 10),
            _RateMeaning(draft: d),
          ] else
            BorrowerField(
              controller: controllers.interestAmount,
              label: 'Interest amount (whole loan)',
              required: true,
              prefixText: '₹ ',
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: moneyFormatters,
              valid: d.interestAmount != null,
            ),
          const SizedBox(height: 6),
          // Owner, 5 Dec 2026: interest is always Flat for new loans
          // (Reducing / bank style confused people), so no choice is shown.
          const Text(
            'Flat interest: on the full loan amount, same in every EMI.',
            style: TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
          const SizedBox(height: 12),
          if (d.upfrontAllowed)
            SwitchRow(
              title: 'Take full interest at payout',
              subtitle: 'Cut from the money given; EMIs are principal only',
              value: d.upfrontInterest,
              onChanged: (v) =>
                  cubit.update((x) => x.copyWith(upfrontInterest: v)),
            ),
          if (p != null && p.interestTotal > 0)
            InfoNote(
              icon: Icons.calculate_rounded,
              text: 'Total interest: ${inr(p.interestTotal)}',
            ),
        ],
      ],
    );
  }
}

/// Spells out what the rate means, so "18% per month" is never mistaken for
/// "18% on the loan".
class _RateMeaning extends StatelessWidget {
  const _RateMeaning({required this.draft});

  final LoanDraft draft;

  @override
  Widget build(BuildContext context) {
    final principal = draft.principal ?? 0;
    final rate = draft.ratePercent ?? 0;
    if (principal <= 0 || rate <= 0) return const SizedBox.shrink();
    final each = principal * rate / 100;
    return switch (draft.ratePer) {
      RatePer.loan => InfoNote(
        text:
            '${plainNumber(rate)}% once on the loan = ${inr(each)} interest in total.',
      ),
      RatePer.month => InfoNote.warning(
        text:
            '${plainNumber(rate)}% every month = ${inr(each)} each month, for the whole loan.',
      ),
      RatePer.year => InfoNote(
        text: '${plainNumber(rate)}% a year = ${inr(each)} each year.',
      ),
      RatePer.week => InfoNote.warning(
        text: '${plainNumber(rate)}% every week = ${inr(each)} each week.',
      ),
    };
  }
}

// ---------------------------------------------------------------------------
// Step 3: Charges
// ---------------------------------------------------------------------------

class LoanChargesStep extends StatelessWidget {
  const LoanChargesStep({
    super.key,
    required this.controllers,
    required this.onAddCharge,
    required this.onRemoveCharge,
    required this.onToggleUnit,
  });

  final LoanFormControllers controllers;
  final ValueChanged<String> onAddCharge;
  final ValueChanged<int> onRemoveCharge;
  final ValueChanged<int> onToggleUnit;

  static const _presets = ['Processing fee', 'Insurance', 'Document charges'];

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CreateLoanCubit>();
    final state = context.watch<CreateLoanCubit>().state;
    final d = state.draft;
    final p = state.preview;
    final used = {for (final c in d.charges) c.name.trim().toLowerCase()};

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        BorrowerFormSection(
          icon: Icons.receipt_long_rounded,
          color: AppColors.success,
          title: 'Charges',
          subtitle: 'Fees taken when giving the loan',
          badge: 'Optional',
          children: [
            for (var i = 0; i < d.charges.length; i++)
              _ChargeRow(
                index: i,
                charge: d.charges[i],
                controllers: controllers,
                worked: p != null && i < p.charges.length
                    ? p.charges[i].amount
                    : null,
                onRemove: () => onRemoveCharge(i),
                onToggleUnit: () => onToggleUnit(i),
              ),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final name in _presets)
                  if (!used.contains(name.toLowerCase()))
                    ActionChip(
                      avatar: const Icon(Icons.add_rounded, size: 18),
                      label: Text(name),
                      onPressed: () => onAddCharge(name),
                    ),
                ActionChip(
                  avatar: const Icon(Icons.add_rounded, size: 18),
                  label: const Text('Other'),
                  onPressed: () => onAddCharge(''),
                ),
              ],
            ),
            const SizedBox(height: 16),
            if (d.charges.isNotEmpty) ...[
              const FieldLabel('Charges are'),
              ChoiceRow<ChargesCollection>(
                options: const {
                  ChargesCollection.deduct: 'Cut from the loan amount',
                  ChargesCollection.separate: 'Collected separately',
                },
                selected: d.chargesCollection,
                onSelected: (c) =>
                    cubit.update((x) => x.copyWith(chargesCollection: c)),
              ),
              const SizedBox(height: 14),
            ],
          ],
        ),
        const SizedBox(height: 14),
        _PayoutCard(
          principal: d.principal ?? 0,
          payout: p?.payout ?? _estimatePayout(d),
        ),
        const SizedBox(height: 8),
        const Text(
          'EMIs are always made on the full loan amount. Charges carry no '
          'interest or penalty.',
          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    );
  }
}

/// In-hand amount before the server's numbers arrive (kishte not filled yet).
/// Only a display hint: what is saved always comes from the server.
double? _estimatePayout(LoanDraft d) {
  final principal = d.principal ?? 0;
  if (principal <= 0) return null;
  if (d.upfrontAllowed && d.upfrontInterest) return null; // needs the schedule
  if (d.chargesCollection == ChargesCollection.separate) return principal;
  var cut = 0.0;
  for (final c in d.charges) {
    cut += c.isPercent
        ? ((principal * (c.percent ?? 0)) * 100).round() / 10000
        : (c.amount ?? 0);
  }
  return principal - cut;
}

class _ChargeRow extends StatelessWidget {
  const _ChargeRow({
    required this.index,
    required this.charge,
    required this.controllers,
    required this.worked,
    required this.onRemove,
    required this.onToggleUnit,
  });

  final int index;
  final LoanCharge charge;
  final LoanFormControllers controllers;
  final double? worked;
  final VoidCallback onRemove;
  final VoidCallback onToggleUnit;

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 12, 4, 0),
      decoration: BoxDecoration(
        border: Border.all(color: const Color(0xFFE6E8F0)),
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: BorrowerField(
                  controller: controllers.chargeNames[index],
                  label: 'Charge name',
                  required: true,
                  textCapitalization: TextCapitalization.sentences,
                ),
              ),
              IconButton(
                tooltip: 'Remove charge',
                onPressed: onRemove,
                icon: const Icon(
                  Icons.close_rounded,
                  color: AppColors.textMuted,
                ),
              ),
            ],
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: BorrowerField(
                  controller: controllers.chargeValues[index],
                  label: charge.isPercent ? 'Percent of loan' : 'Amount',
                  required: true,
                  prefixText: charge.isPercent ? '% ' : '₹ ',
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  inputFormatters: moneyFormatters,
                  helper: charge.isPercent && worked != null
                      ? '= ${inr(worked!)}'
                      : null,
                ),
              ),
              const SizedBox(width: 8),
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: SegmentedButton<bool>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: false, label: Text('₹')),
                    ButtonSegment(value: true, label: Text('%')),
                  ],
                  selected: {charge.isPercent},
                  onSelectionChanged: (_) => onToggleUnit(),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _PayoutCard extends StatelessWidget {
  const _PayoutCard({required this.principal, required this.payout});

  final double principal;
  final double? payout;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.navy,
        borderRadius: BorderRadius.circular(20),
      ),
      child: Row(
        children: [
          Expanded(child: _money('Loan amount', inr(principal))),
          const Icon(Icons.arrow_forward_rounded, color: AppColors.onNavyMuted),
          const SizedBox(width: 12),
          Expanded(
            child: _money(
              'Borrower gets in hand',
              payout == null ? '—' : inr(payout!),
              end: true,
            ),
          ),
        ],
      ),
    );
  }

  Widget _money(String label, String value, {bool end = false}) => Column(
    crossAxisAlignment: end ? CrossAxisAlignment.end : CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(fontSize: 12, color: AppColors.onNavyMuted),
      ),
      const SizedBox(height: 4),
      Text(
        value,
        style: const TextStyle(
          fontSize: 18,
          fontWeight: FontWeight.w800,
          color: Colors.white,
        ),
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// Step 4: Repayment
// ---------------------------------------------------------------------------

class LoanRepaymentStep extends StatelessWidget {
  const LoanRepaymentStep({
    super.key,
    required this.controllers,
    required this.onPenaltyPercent,
  });

  final LoanFormControllers controllers;

  /// The % helper next to the penalty: sets the ₹ amount from the loan amount.
  final ValueChanged<String> onPenaltyPercent;

  static const _dayNames = ['Sun', 'Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat'];

  @override
  Widget build(BuildContext context) {
    final cubit = context.read<CreateLoanCubit>();
    final state = context.watch<CreateLoanCubit>().state;
    final d = state.draft;
    final p = state.preview;
    final far = DateTime(d.givenOn.year + 30, d.givenOn.month, d.givenOn.day);
    final dayAfter = d.givenOn.add(const Duration(days: 1));

    final schedule = switch (d.kind) {
      LoanKind.emi => BorrowerFormSection(
        icon: Icons.event_repeat_rounded,
        color: AppColors.primary,
        title: 'EMIs',
        subtitle: 'How often and how many',
        children: [
          const FieldLabel('Collect'),
          ChoiceRow<Frequency>(
            options: const {
              Frequency.daily: 'Daily',
              Frequency.weekly: 'Weekly',
              Frequency.monthly: 'Monthly',
            },
            selected: d.frequency,
            onSelected: (f) =>
                cubit.update((x) => x.copyWith(frequency: f, firstDueOn: null)),
          ),
          const SizedBox(height: 14),
          if (d.frequency == Frequency.daily) ...[
            const FieldLabel('Collection days'),
            Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var day = 0; day < 7; day++)
                  FilterChip(
                    label: Text(_dayNames[day]),
                    selected: d.weekdays.contains(day),
                    showCheckmark: false,
                    onSelected: (on) => cubit.update(
                      (x) => x.copyWith(
                        firstDueOn: null,
                        weekdays: on
                            ? {...x.weekdays, day}
                            : ({...x.weekdays}..remove(day)),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
          ],
          BorrowerField(
            controller: controllers.count,
            label: 'Number of EMIs',
            required: true,
            icon: Icons.format_list_numbered_rounded,
            keyboardType: TextInputType.number,
            inputFormatters: wholeNumberFormatters,
            valid: (d.count ?? 0) > 0,
          ),
          DateTile(
            label: 'First EMI on',
            value: d.firstDueOn ?? p?.firstDueOn,
            placeholder: 'Automatic',
            trailing: d.firstDueOn == null
                ? null
                : TextButton(
                    onPressed: () =>
                        cubit.update((x) => x.copyWith(firstDueOn: null)),
                    child: const Text('Auto'),
                  ),
            onTap: () async {
              final picked = await _pickDate(
                context,
                initial: d.firstDueOn ?? p?.firstDueOn ?? dayAfter,
                first: dayAfter,
                last: far,
              );
              if (picked != null) {
                cubit.update((x) => x.copyWith(firstDueOn: picked));
              }
            },
          ),
          if (d.firstDueOn != null && p?.firstDueChoice != null)
            FirstDueGraceChoice(
              choice: p!.firstDueChoice!,
              count: p.installmentCount,
              grace: d.firstDueGrace,
              onChanged: (g) =>
                  cubit.update((x) => x.copyWith(firstDueGrace: g)),
            ),
        ],
      ),
      LoanKind.oneTime => BorrowerFormSection(
        icon: Icons.event_available_rounded,
        color: AppColors.primary,
        title: 'Pay back on',
        subtitle: 'The whole amount on one date',
        children: [
          DateTile(
            label: 'Due date',
            value: d.dueOn,
            onTap: () async {
              final picked = await _pickDate(
                context,
                initial:
                    d.dueOn ??
                    DateTime(
                      d.givenOn.year,
                      d.givenOn.month + 1,
                      d.givenOn.day,
                    ),
                first: dayAfter,
                last: far,
              );
              if (picked != null) {
                cubit.update((x) => x.copyWith(dueOn: picked));
              }
            },
          ),
        ],
      ),
      LoanKind.byaj => BorrowerFormSection(
        icon: Icons.event_repeat_rounded,
        color: AppColors.byaj,
        title: 'Byaj every month',
        subtitle: 'No fixed end date',
        children: [
          InfoNote(
            text:
                'Byaj is due on the ${d.givenOn.day}${_suffix(d.givenOn.day)} '
                'of every month. Principal can be returned any time, in parts.',
          ),
        ],
      ),
    };

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        schedule,
        const SizedBox(height: 14),
        BorrowerFormSection(
          icon: Icons.gavel_rounded,
          color: AppColors.danger,
          title: 'Penalty for late payment',
          subtitle: d.kind == LoanKind.byaj
              ? 'Added once to each month\'s byaj not paid on time'
              : 'Added once to each EMI not paid on time',
          badge: 'Optional',
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  flex: 3,
                  child: BorrowerField(
                    controller: controllers.penalty,
                    label: 'Penalty',
                    prefixText: '₹ ',
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: moneyFormatters,
                  ),
                ),
                const SizedBox(width: 10),
                Expanded(
                  flex: 2,
                  child: TextField(
                    controller: controllers.penaltyPercent,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    inputFormatters: moneyFormatters,
                    onChanged: onPenaltyPercent,
                    decoration: const InputDecoration(
                      labelText: '% of loan',
                      suffixText: '%',
                      isDense: true,
                    ),
                  ),
                ),
              ],
            ),
            BorrowerField(
              controller: controllers.grace,
              label: 'Grace days',
              helper: 'Days after the due date before the penalty is added',
              icon: Icons.hourglass_bottom_rounded,
              keyboardType: TextInputType.number,
              inputFormatters: wholeNumberFormatters,
            ),
            if (d.penaltyAmount > 0)
              InfoNote(
                text: d.kind == LoanKind.byaj
                    ? 'A month\'s byaj not paid on time gets ${inr(d.penaltyAmount)} added, once.'
                    : 'Example: an EMI not paid on time gets ${inr(d.penaltyAmount)} added, once. '
                          'You can change or waive it when collecting.',
              ),
          ],
        ),
      ],
    );
  }

  static String _suffix(int day) {
    if (day >= 11 && day <= 13) return 'th';
    return switch (day % 10) {
      1 => 'st',
      2 => 'nd',
      3 => 'rd',
      _ => 'th',
    };
  }
}
