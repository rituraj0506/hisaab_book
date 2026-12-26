import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../employees/presentation/widgets/popup_card.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../../payments/data/models/payment_models.dart'
    show PaymentMode, PaymentPurpose;
import '../../data/models/staff_models.dart';
import '../../domain/staff_repository.dart';

/// An employee takes money on a loan. Closes with the saved collection, or null.
class StaffCollectSheet extends StatefulWidget {
  const StaffCollectSheet({
    super.key,
    required this.borrowerName,
    required this.loan,
  });

  final String borrowerName;
  final StaffLoan loan;

  static Future<StaffCollection?> show(
    BuildContext context, {
    required String borrowerName,
    required StaffLoan loan,
  }) => showModalBottomSheet<StaffCollection>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (_) => StaffCollectSheet(borrowerName: borrowerName, loan: loan),
  );

  @override
  State<StaffCollectSheet> createState() => _StaffCollectSheetState();
}

class _StaffCollectSheetState extends State<StaffCollectSheet> {
  final _amount = TextEditingController();
  final _note = TextEditingController();
  late DateTime _date = _today;
  PaymentMode _mode = PaymentMode.cash;
  late PaymentPurpose _purpose = widget.loan.emiCollected
      ? PaymentPurpose.penalty
      : PaymentPurpose.kisht;
  bool _saving = false;
  String? _error;

  /// One key per sheet: trying again after a network error cannot save it twice.
  final _key = List.generate(
    24,
    (_) => Random.secure().nextInt(16).toRadixString(16),
  ).join();

  static DateTime get _today => DateUtils.dateOnly(DateTime.now());

  bool get _penalty => _purpose == PaymentPurpose.penalty;

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final from = widget.loan.collectFrom ?? _today;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: from.isAfter(_today) ? _today : from,
      lastDate: _today,
    );
    if (picked != null) setState(() => _date = picked);
  }

  /// More than what is due now: an advance, or a typing mistake.
  Future<bool> _confirmed(double amount) async {
    final l = widget.loan;
    // While something waits the server refuses more than the due.
    if (_penalty || l.emiWaiting) return true;
    final extra = ((amount - l.dueNow) * 100).round() / 100;
    if (extra <= 0) return true;
    return PopupCard.confirm(
      context,
      icon: Icons.warning_amber_rounded,
      color: AppColors.byaj,
      title: l.dueNow > 0 ? 'More than what is due' : 'Nothing is due now',
      message: 'Check the amount with ${widget.borrowerName}.',
      action: 'Yes, collect',
      children: [
        PopupPoints([
          if (l.dueNow > 0)
            (Icons.event_available_rounded, 'Due now: ${inr(l.dueNow)}'),
          (Icons.payments_outlined, 'You entered: ${inr(amount)}'),
          (
            Icons.fast_forward_rounded,
            l.kind == 'emi'
                ? '${inr(extra)} will go to the next EMIs'
                : '${inr(extra)} will be taken in advance',
          ),
        ]),
      ],
    );
  }

  Future<void> _save() async {
    final amount = parseAmount(_amount.text)!;
    if (!await _confirmed(amount) || !mounted) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await context.read<StaffRepository>().collect(
        widget.loan.id,
        amount: amount,
        date: _date,
        mode: _mode,
        purpose: _purpose,
        note: _note.text,
        idempotencyKey: _key,
      );
      if (mounted) Navigator.of(context).pop(saved);
    } catch (e) {
      if (mounted) {
        setState(() {
          _saving = false;
          _error = e.toString();
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final l = widget.loan;
    final amount = parseAmount(_amount.text) ?? 0;
    final quick = _penalty
        ? [('Penalty', l.penaltyStillDue)]
        : l.emiWaiting
        ? [('Still due', l.emiStillDue)]
        : [
            if (l.late.amount > 0) ('Late', l.late.amount),
            if (l.dueToday > 0) ('Due today', l.dueToday),
            if (l.late.amount > 0 && l.dueToday > 0)
              ('Late + today', l.late.amount + l.dueToday),
            if (l.dueToday == 0 && l.nextDue != null)
              ('Next due', l.nextDue!.amount),
          ];
    return PopScope(
      canPop: !_saving, // the answer (and the receipt) is on its way
      child: SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(
          20,
          20,
          20,
          20 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Collect payment',
              style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
            ),
            Text(
              '${widget.borrowerName} · ${l.loanNumber}',
              style: const TextStyle(color: AppColors.textMuted),
            ),
            if (l.waiting > 0)
              Container(
                margin: const EdgeInsets.only(top: 12),
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: AppColors.byajSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Text(
                  '${inr(l.waiting)} was already collected on this loan and is '
                  'waiting for approval.',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (l.penaltyStillDue > 0 && !l.emiCollected) ...[
              const FieldLabel('Paying for'),
              ChoiceRow<PaymentPurpose>(
                options: {
                  PaymentPurpose.kisht: l.kind == 'emi'
                      ? 'EMI'
                      : 'Loan payment',
                  PaymentPurpose.penalty: 'Penalty',
                },
                selected: _purpose,
                // The typed amount was for the other one.
                onSelected: (p) => setState(() {
                  if (p != _purpose) _amount.clear();
                  _purpose = p;
                }),
              ),
            ],
            const SizedBox(height: 14),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (final (label, value) in quick)
                  ActionChip(
                    label: Text('$label ${inr(value)}'),
                    onPressed: () => setState(
                      () => _amount.text = plainNumber(
                        double.parse(value.toStringAsFixed(2)),
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 14),
            TextField(
              controller: _amount,
              onChanged: (_) => setState(() {}),
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              inputFormatters: moneyFormatters,
              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
              decoration: InputDecoration(
                labelText: _penalty ? 'Penalty received' : 'Amount received',
                prefixText: '₹ ',
              ),
            ),
            const SizedBox(height: 12),
            DateTile(label: 'Received on', value: _date, onTap: _pickDate),
            const FieldLabel('Paid by'),
            ChoiceRow<PaymentMode>(
              options: {for (final m in PaymentMode.values) m: m.label},
              selected: _mode,
              onSelected: (m) => setState(() => _mode = m),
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
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            const SizedBox(height: 16),
            SizedBox(
              height: 52,
              child: FilledButton(
                onPressed: amount > 0 && !_saving ? _save : null,
                style: FilledButton.styleFrom(
                  backgroundColor: AppColors.success,
                ),
                child: Text(
                  _saving
                      ? 'Saving…'
                      : amount > 0
                      ? 'Collect ${inr(amount)}'
                      : 'Enter the amount',
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
