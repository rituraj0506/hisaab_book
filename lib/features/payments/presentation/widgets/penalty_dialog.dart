import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../loans/data/models/loan_preview.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../domain/payments_repository.dart';

/// Add penalty or waive it (amount + reason), saved here. Returns the loan
/// after the change, or null if cancelled.
class PenaltyDialog extends StatefulWidget {
  const PenaltyDialog({
    super.key,
    required this.loanId,
    required this.action,
    this.kishtNo,
    this.maxWaive,
  });

  final String loanId;
  final PenaltyAction action;

  /// EMI / one-time loans; null for byaj.
  final int? kishtNo;

  /// Penalty left to waive (waive only).
  final double? maxWaive;

  static Future<LoanPreview?> show(
    BuildContext context, {
    required String loanId,
    required PenaltyAction action,
    int? kishtNo,
    double? maxWaive,
  }) => showDialog<LoanPreview>(
    context: context,
    builder: (_) => RepositoryProvider.value(
      value: context.read<PaymentsRepository>(),
      child: PenaltyDialog(
        loanId: loanId,
        action: action,
        kishtNo: kishtNo,
        maxWaive: maxWaive,
      ),
    ),
  );

  @override
  State<PenaltyDialog> createState() => _PenaltyDialogState();
}

class _PenaltyDialogState extends State<PenaltyDialog> {
  final _amount = TextEditingController();
  final _reason = TextEditingController();

  /// One key for this dialog: Save again after a timeout never changes the
  /// penalty twice (BUG-13).
  final _key = _randomKey();

  static String _randomKey() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }
  bool _saving = false;
  String? _error;

  bool get _waive => widget.action == PenaltyAction.waive;

  @override
  void initState() {
    super.initState();
    if (_waive && widget.maxWaive != null) {
      _amount.text = plainNumber(widget.maxWaive);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _reason.dispose();
    super.dispose();
  }

  String? get _problem {
    final a = parseAmount(_amount.text);
    if (a == null || a <= 0) return 'Enter the amount';
    if (_waive && widget.maxWaive != null && a > widget.maxWaive! + 0.001) {
      return 'Only ${inr(widget.maxWaive!)} penalty is left to waive';
    }
    if (_reason.text.trim().length < 3) return 'Say why';
    return null;
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final loan = await context.read<PaymentsRepository>().adjustPenalty(
        widget.loanId,
        action: widget.action,
        amount: parseAmount(_amount.text)!,
        kishtNo: widget.kishtNo,
        reason: _reason.text,
        idempotencyKey: _key,
      );
      if (mounted) Navigator.of(context).pop(loan);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException
            ? e.message
            : 'Could not save. Check your internet.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final problem = _problem;
    final title = _waive ? 'Waive penalty' : 'Add penalty';
    return AlertDialog(
      title: Text(
        widget.kishtNo == null ? title : '$title · kisht ${widget.kishtNo}',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            _waive
                ? 'The borrower will not have to pay this part of the penalty.'
                : 'Added on top of the automatic penalty. Collected before interest and principal.',
            style: const TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _amount,
            autofocus: !_waive,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: moneyFormatters,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Amount',
              prefixText: '₹ ',
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _reason,
            autofocus: _waive,
            maxLength: 200,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              labelText: 'Why?',
              hintText: _waive
                  ? 'e.g. paid next day, regular customer'
                  : 'e.g. second reminder visit',
              counterText: '',
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: problem == null && !_saving ? _save : null,
          style: FilledButton.styleFrom(
            backgroundColor: _waive ? AppColors.success : AppColors.danger,
            minimumSize: const Size(0, 40),
          ),
          child: _saving
              ? const SizedBox(
                  width: 18,
                  height: 18,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: Colors.white,
                  ),
                )
              : Text(title),
        ),
      ],
    );
  }
}
