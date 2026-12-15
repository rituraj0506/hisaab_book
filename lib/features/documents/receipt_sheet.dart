import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';
import 'package:share_plus/share_plus.dart';

import '../../core/theme/app_colors.dart';
import '../auth/presentation/cubits/auth_cubit.dart';
import '../loans/data/models/loan_preview.dart';
import '../loans/presentation/widgets/loan_form_widgets.dart';
import '../payments/data/models/payment_models.dart';
import '../reports/pdf/report_pdf.dart' show loadReportFonts;
import 'amount_words.dart';
import 'receipt.dart';

/// A payment's receipt: a short preview, then share it as a PDF or as a text message.
class ReceiptSheet extends StatefulWidget {
  const ReceiptSheet({super.key, required this.data});

  final ReceiptData data;

  // Swapped in tests (no phone share screen there).
  static Future<void> Function(Uint8List bytes, String fileName) sharePdf = (
    bytes,
    name,
  ) => Printing.sharePdf(bytes: bytes, filename: name);
  static Future<void> Function(String text) shareText = (text) =>
      SharePlus.instance.share(ShareParams(text: text));
  static Future<({pw.Font regular, pw.Font bold})> Function() fonts =
      loadReportFonts;

  /// The signed-in lender (business name, else name; and mobile).
  static ReceiptLender lenderOf(BuildContext context) {
    try {
      final user = context.read<AuthCubit>().state.user;
      if (user != null) {
        return ReceiptLender(name: user.displayName, mobile: user.mobile);
      }
    } catch (_) {
      // No account in this tree (tests): a plain heading.
    }
    return const ReceiptLender(name: 'AK Finance');
  }

  static Future<void> show(
    BuildContext context, {
    required LedgerEntry payment,
    required LoanPreview loan,
  }) {
    final data = ReceiptData(
      lender: lenderOf(context),
      loan: loan,
      payment: payment,
    );
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => ReceiptSheet(data: data),
    );
  }

  @override
  State<ReceiptSheet> createState() => _ReceiptSheetState();
}

class _ReceiptSheetState extends State<ReceiptSheet> {
  bool _working = false;
  String? _error;

  Future<void> _run(Future<void> Function() job) async {
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await job();
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not share the receipt. Try again.');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _pdf() => _run(() async {
    final f = await ReceiptSheet.fonts();
    final bytes = await buildReceiptPdf(
      widget.data,
      regular: f.regular,
      bold: f.bold,
    );
    await ReceiptSheet.sharePdf(bytes, widget.data.fileName);
  });

  Future<void> _text() =>
      _run(() => ReceiptSheet.shareText(widget.data.toText()));

  @override
  Widget build(BuildContext context) {
    final r = widget.data;
    final p = r.payment;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 20),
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
          Text(
            p.receiptNo == null ? 'Receipt' : 'Receipt ${p.receiptNo}',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          Text(
            '${r.loan.borrowerName ?? 'Borrower'} · ${r.when}',
            style: const TextStyle(color: AppColors.textMuted),
          ),
          if (r.cancelled)
            Container(
              margin: const EdgeInsets.only(top: 10),
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: AppColors.dangerSoft,
                borderRadius: BorderRadius.circular(12),
              ),
              child: Text(
                'CANCELLED — this payment was undone${p.reason == null ? '' : ': ${p.reason}'}',
                style: const TextStyle(
                  color: AppColors.danger,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  inr(p.amount),
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  rupeesInWords(p.amount),
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                AmountLine(label: 'For', value: r.purposeLabel),
                AmountLine(label: 'Paid by', value: r.modeLabel),
                for (final (label, value) in r.parts)
                  AmountLine(label: label, value: inr(value)),
                if (r.balanceLines.isNotEmpty) ...[
                  const Divider(height: 16),
                  for (final (label, value) in r.balanceLines)
                    AmountLine(
                      label: label,
                      value: value,
                      strong: label == 'Total left',
                    ),
                ],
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
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: _working ? null : _pdf,
              style: FilledButton.styleFrom(
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(16),
                ),
              ),
              icon: const Icon(Icons.picture_as_pdf_rounded),
              label: const Text(
                'Share PDF',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
          ),
          const SizedBox(height: 8),
          OutlinedButton.icon(
            onPressed: _working ? null : _text,
            icon: const Icon(Icons.chat_rounded),
            label: const Text('Share as text (WhatsApp)'),
          ),
        ],
      ),
    );
  }
}
