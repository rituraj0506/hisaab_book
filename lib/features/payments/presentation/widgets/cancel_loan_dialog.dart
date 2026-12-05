import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../loans/data/models/loan_preview.dart';
import '../../domain/payments_repository.dart';

/// Cancel a loan entered by mistake (with a reason). Returns the cancelled
/// loan, or null if the lender kept it.
class CancelLoanDialog extends StatefulWidget {
  const CancelLoanDialog({super.key, required this.loan});

  final LoanPreview loan;

  static Future<LoanPreview?> show(BuildContext context, LoanPreview loan) =>
      showDialog<LoanPreview>(
        context: context,
        builder: (_) => RepositoryProvider.value(
          value: context.read<PaymentsRepository>(),
          child: CancelLoanDialog(loan: loan),
        ),
      );

  @override
  State<CancelLoanDialog> createState() => _CancelLoanDialogState();
}

class _CancelLoanDialogState extends State<CancelLoanDialog> {
  final _reason = TextEditingController();
  bool _saving = false;
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final loan = await context.read<PaymentsRepository>().cancelLoan(
        widget.loan.id!,
        reason: _reason.text,
      );
      if (mounted) Navigator.of(context).pop(loan);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException
            ? e.message
            : 'Could not cancel. Check your internet.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final ok = _reason.text.trim().length >= 3 && !_saving;
    return AlertDialog(
      title: Text('Cancel ${widget.loan.loanNumber ?? 'this loan'}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Only for a loan entered by mistake. It stays in history as cancelled, is left out of '
            'every total, and cannot be used again. This cannot be undone.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            autofocus: true,
            maxLength: 200,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Why? (e.g. wrong borrower)',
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
          child: const Text('Keep loan'),
        ),
        FilledButton(
          onPressed: ok ? _save : null,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.danger,
            minimumSize: const Size(0, 40),
          ),
          child: const Text('Cancel loan'),
        ),
      ],
    );
  }
}
