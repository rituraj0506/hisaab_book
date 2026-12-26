import 'package:flutter/material.dart';

import '../../../documents/receipt_sheet.dart';

import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../loans/data/models/loan_preview.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../data/models/payment_models.dart';
import '../../domain/payments_repository.dart';

/// "HISTORY" card on a loan: money given, payments, undos. The latest payment
/// (less than 7 days old) has an Undo button.
class LoanHistory extends StatefulWidget {
  const LoanHistory({
    super.key,
    required this.loanId,
    required this.version,
    required this.onUndone,
    this.loan,
  });

  /// When given, every payment gets a "Receipt" button (client requirement R5).
  final LoanPreview? loan;

  final String loanId;

  /// Change it to load again (after a payment or an undo).
  final int version;

  /// The loan after an undo.
  final ValueChanged<LoanPreview> onUndone;

  @override
  State<LoanHistory> createState() => _LoanHistoryState();
}

class _LoanHistoryState extends State<LoanHistory> {
  List<LedgerEntry>? _items;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(LoanHistory old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version) _load();
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final items = await context.read<PaymentsRepository>().history(
        widget.loanId,
      );
      if (mounted) setState(() => _items = items);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _undo(LedgerEntry e) async {
    final repo = context.read<PaymentsRepository>();
    final messenger = ScaffoldMessenger.of(context);
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _UndoDialog(entry: e),
    );
    if (reason == null) return;
    try {
      final loan = await repo.undoPayment(widget.loanId, e.id, reason: reason);
      widget.onUndone(loan);
      messenger.showSnackBar(
        SnackBar(content: Text('Payment of ${inr(e.amount)} undone')),
      );
    } catch (err) {
      messenger.showSnackBar(
        SnackBar(
          backgroundColor: AppColors.danger,
          content: Text(
            err is ApiException
                ? err.message
                : 'Could not undo. Check your internet.',
          ),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final items = _items;
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'HISTORY',
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w800,
              color: AppColors.textSecondary,
              letterSpacing: 0.3,
            ),
          ),
          const SizedBox(height: 8),
          if (_failed)
            TextButton.icon(
              onPressed: _load,
              icon: const Icon(Icons.refresh_rounded),
              label: const Text('Could not load history. Tap to try again'),
            )
          else if (items == null)
            const Padding(
              padding: EdgeInsets.all(12),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            )
          else
            for (final e in items)
              _EntryRow(
                entry: e,
                onUndo: () => _undo(e),
                onReceipt: widget.loan == null || e.type != LedgerType.payment
                    ? null
                    : () => ReceiptSheet.show(
                        context,
                        payment: e,
                        loan: widget.loan!,
                      ),
              ),
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.onUndo, this.onReceipt});

  final LedgerEntry entry;
  final VoidCallback onUndo;
  final VoidCallback? onReceipt;

  @override
  Widget build(BuildContext context) {
    final e = entry;
    final (icon, color, title) = switch (e.type) {
      LedgerType.disbursal => (
        Icons.north_east_rounded,
        AppColors.primary,
        'Loan given',
      ),
      LedgerType.paymentReversal => (
        Icons.undo_rounded,
        AppColors.textMuted,
        'Payment undone',
      ),
      LedgerType.payment => (
        Icons.south_west_rounded,
        AppColors.success,
        switch (e.purpose) {
          PaymentPurpose.penalty => 'Penalty received',
          PaymentPurpose.settle => 'Received · loan settled',
          PaymentPurpose.kisht => 'Received',
        },
      ),
      LedgerType.penaltyAdded => (
        Icons.gavel_rounded,
        AppColors.danger,
        'Penalty added',
      ),
      LedgerType.penaltyWaived => (
        Icons.money_off_rounded,
        AppColors.success,
        'Penalty waived',
      ),
      LedgerType.loanCancelled => (
        Icons.block_rounded,
        AppColors.textMuted,
        'Loan cancelled',
      ),
    };
    final penaltyEntry =
        e.type == LedgerType.penaltyAdded ||
        e.type == LedgerType.penaltyWaived ||
        e.type == LedgerType.loanCancelled;
    final split = e.split;
    final details = <String>[
      AppTheme.date(e.date),
      if (e.mode != null) e.mode!.label,
      if (e.kishtNo != null) 'EMI ${e.kishtNo}',
      if (e.type == LedgerType.payment && split != null) ...[
        if (split.discount > 0) 'Discount ${inr(split.discount)}',
        if (split.charges > 0) 'Charges ${inr(split.charges)}',
        if (split.penalty > 0) 'Penalty ${inr(split.penalty)}',
        if (split.interest > 0) 'Interest ${inr(split.interest)}',
        if (split.principal > 0) 'Principal ${inr(split.principal)}',
      ],
    ].join(' · ');
    final muted = e.reversed || e.type == LedgerType.paymentReversal;

    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              shape: BoxShape.circle,
            ),
            child: Icon(icon, size: 17, color: color),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        e.reversed ? '$title (undone)' : title,
                        style: TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                          color: muted
                              ? AppColors.textMuted
                              : AppColors.textPrimary,
                        ),
                      ),
                    ),
                    Text(
                      inr(e.amount),
                      style: TextStyle(
                        fontSize: 14.5,
                        fontWeight: FontWeight.w800,
                        color: muted ? AppColors.textMuted : color,
                        decoration: e.reversed
                            ? TextDecoration.lineThrough
                            : null,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 2),
                Text(
                  details,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
                if (e.collectedBy != null)
                  Text(
                    'Collected by ${e.collectedBy!.name} · ${e.collectedBy!.receiptNo}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if ((e.note ?? '').isNotEmpty)
                  Text(
                    e.note!,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if (e.reason != null && (muted || penaltyEntry))
                  Text(
                    'Reason: ${e.reason}',
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.textSecondary,
                    ),
                  ),
                if (e.canUndo || onReceipt != null)
                  Wrap(
                    spacing: 4,
                    children: [
                      if (onReceipt != null)
                        TextButton.icon(
                          onPressed: onReceipt,
                          style: TextButton.styleFrom(
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          icon: const Icon(
                            Icons.receipt_long_rounded,
                            size: 16,
                          ),
                          label: const Text('Receipt'),
                        ),
                      if (e.canUndo)
                        TextButton.icon(
                          onPressed: onUndo,
                          style: TextButton.styleFrom(
                            foregroundColor: AppColors.danger,
                            minimumSize: const Size(0, 34),
                            padding: const EdgeInsets.symmetric(horizontal: 6),
                          ),
                          icon: const Icon(Icons.undo_rounded, size: 16),
                          label: const Text('Undo'),
                        ),
                    ],
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Asks why; returns the reason, or null if cancelled.
class _UndoDialog extends StatefulWidget {
  const _UndoDialog({required this.entry});

  final LedgerEntry entry;

  @override
  State<_UndoDialog> createState() => _UndoDialogState();
}

class _UndoDialogState extends State<_UndoDialog> {
  final _reason = TextEditingController();

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final ok = _reason.text.trim().length >= 3;
    return AlertDialog(
      title: Text('Undo payment of ${inr(widget.entry.amount)}?'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'The loan goes back to how it was before this payment. Both entries stay in the history.',
            style: TextStyle(color: AppColors.textSecondary),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _reason,
            autofocus: true,
            maxLength: 200,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              labelText: 'Why? (e.g. entered twice)',
              counterText: '',
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Keep it'),
        ),
        FilledButton(
          onPressed: ok
              ? () => Navigator.pop(context, _reason.text.trim())
              : null,
          style: FilledButton.styleFrom(
            backgroundColor: AppColors.danger,
            minimumSize: const Size(0, 40),
          ),
          child: const Text('Undo payment'),
        ),
      ],
    );
  }
}
