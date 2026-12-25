import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../documents/amount_words.dart';
import '../../../documents/receipt_sheet.dart' show ReceiptSheet;
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../data/collection_receipt.dart';
import '../../data/models/staff_models.dart';

/// The receipt of an employee's collection: share it as PDF or text, or cancel the
/// collection while the lender has not decided.
class CollectionReceiptSheet extends StatefulWidget {
  const CollectionReceiptSheet({
    super.key,
    required this.collection,
    this.onCancel,
  });

  final StaffCollection collection;

  /// Null: no cancel button.
  final Future<void> Function()? onCancel;

  /// True when it was cancelled here.
  static Future<bool> show(
    BuildContext context,
    StaffCollection collection, {
    Future<void> Function()? onCancel,
  }) async =>
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) =>
            CollectionReceiptSheet(collection: collection, onCancel: onCancel),
      ) ??
      false;

  @override
  State<CollectionReceiptSheet> createState() => _CollectionReceiptSheetState();
}

class _CollectionReceiptSheetState extends State<CollectionReceiptSheet> {
  bool _working = false;
  String? _error;

  Future<void> _run(Future<void> Function() job, {String? failed}) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await job();
    } catch (e) {
      if (mounted) setState(() => _error = failed ?? e.toString());
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _share(Future<void> Function() job) =>
      _run(job, failed: 'Could not share the receipt. Try again.');

  Future<void> _pdf() => _share(() async {
    final f = await ReceiptSheet.fonts();
    final bytes = await buildCollectionReceiptPdf(
      widget.collection,
      regular: f.regular,
      bold: f.bold,
    );
    await ReceiptSheet.sharePdf(bytes, widget.collection.fileName);
  });

  Future<void> _cancel() async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Cancel this collection?'),
        content: Text(
          'Receipt ${widget.collection.receiptNo} will not be valid any more. '
          'Do this only for a wrong entry.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep it'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text(
              'Cancel collection',
              style: TextStyle(color: AppColors.danger),
            ),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _run(() async {
      await widget.onCancel!();
      if (mounted) Navigator.pop(context, true);
    });
  }

  @override
  Widget build(BuildContext context) {
    final c = widget.collection;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Receipt ${c.receiptNo}',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          Text(
            c.statusLine,
            style: TextStyle(
              fontWeight: FontWeight.w700,
              color: c.valid ? AppColors.textSecondary : AppColors.danger,
            ),
          ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  inr(c.amount),
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  rupeesInWords(c.amount),
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                for (final (label, value) in c.lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(color: AppColors.textMuted),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            value,
                            textAlign: TextAlign.right,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                _error!,
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const SizedBox(height: 14),
          FilledButton.icon(
            onPressed: _working ? null : _pdf,
            icon: const Icon(Icons.picture_as_pdf_rounded),
            label: const Text('Share PDF'),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _working
                ? null
                : () => _share(() => ReceiptSheet.shareText(c.toText())),
            icon: const Icon(Icons.chat_rounded),
            label: const Text('Share as text (WhatsApp)'),
          ),
          if (widget.onCancel != null && c.status == CollectionStatus.pending)
            TextButton(
              onPressed: _working ? null : _cancel,
              child: const Text(
                'Cancel this collection',
                style: TextStyle(color: AppColors.danger),
              ),
            ),
        ],
      ),
    );
  }
}
