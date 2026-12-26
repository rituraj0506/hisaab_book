import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../data/models/staff_models.dart';
import '../../domain/staff_repository.dart';
import '../widgets/collection_receipt_sheet.dart';
import '../widgets/staff_collect_sheet.dart';
import '../widgets/staff_loader.dart';
import 'staff_borrowers_page.dart' show daysText;

/// One assigned borrower: call, address, and what to collect on each loan.
class StaffBorrowerPage extends StatelessWidget {
  const StaffBorrowerPage({super.key, required this.borrower});

  /// From the list; the address and loans are loaded here.
  final StaffBorrower borrower;

  static Future<void> open(BuildContext context, StaffBorrower borrower) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => StaffBorrowerPage(borrower: borrower),
        ),
      );

  // Swapped in tests (no phone app there). False: this device cannot call.
  static Future<bool> Function(Uri uri) dial = launchUrl;

  Future<void> _call(BuildContext context, String mobile) async {
    final messenger = ScaffoldMessenger.of(context);
    var ok = false;
    try {
      ok = await dial(Uri(scheme: 'tel', path: '+91$mobile'));
    } on Object {
      // Shown below.
    }
    if (ok) return;
    await Clipboard.setData(ClipboardData(text: mobile));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        const SnackBar(
          content: Text('Could not open the phone app. Number copied.'),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Text(borrower.name),
        actions: [
          IconButton(
            tooltip: 'Call',
            onPressed: () => _call(context, borrower.mobile),
            icon: const Icon(Icons.call_rounded, color: AppColors.success),
          ),
        ],
      ),
      body: StaffLoader<StaffBorrower>(
        load: () => context.read<StaffRepository>().getBorrower(borrower.id),
        builder: (context, b) {
          final a = b.address;
          final address = [
            a.line,
            a.landmark,
            a.city,
            a.district,
            a.state,
            a.pincode,
          ].whereType<String>().where((s) => s.isNotEmpty).join(', ');
          return ListView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
            children: [
              _Box(
                children: [
                  _Line('Mobile', '+91 ${b.mobile}'),
                  _Line('Address', address.isEmpty ? 'Not added' : address),
                ],
              ),
              if (b.loans.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Text(
                    'No open loan',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                ),
              for (final l in b.loans) _LoanBox(borrower: b, loan: l),
            ],
          );
        },
      ),
    );
  }
}

class _LoanBox extends StatelessWidget {
  const _LoanBox({required this.borrower, required this.loan});

  final StaffBorrower borrower;
  final StaffLoan loan;

  Future<void> _collect(BuildContext context) async {
    final loader = context
        .findAncestorStateOfType<StaffLoaderState<StaffBorrower>>();
    final saved = await StaffCollectSheet.show(
      context,
      borrowerName: borrower.name,
      loan: loan,
    );
    if (saved == null) return;
    loader?.reload();
    if (context.mounted) await CollectionReceiptSheet.show(context, saved);
  }

  @override
  Widget build(BuildContext context) {
    final l = loan;
    final next = l.nextDue;
    return _Box(
      children: [
        Text(
          l.loanNumber,
          style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 4),
        if (l.emiLabel != null) _Line(l.emiLabel!, inr(l.emiAmount)),
        if (l.dueToday > 0)
          _Line('Due today', inr(l.dueToday), color: AppColors.success)
        else if (next != null)
          _Line(
            'Next due',
            '${inr(next.amount)} on ${AppTheme.date(next.dueOn)}',
          ),
        if (l.late.amount > 0)
          _Line(
            'Late · ${daysText(l.late.days)}',
            inr(l.late.amount),
            color: AppColors.danger,
          ),
        for (final e in l.lateEmis)
          Padding(
            padding: const EdgeInsets.only(left: 12),
            child: _Line('Due ${AppTheme.date(e.dueOn)}', inr(e.amount)),
          ),
        if (l.penaltyDue > 0)
          _Line('Penalty', inr(l.penaltyDue), color: AppColors.byaj),
        if (l.waiting > 0)
          Container(
            margin: const EdgeInsets.only(top: 8),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.byajSoft,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.hourglass_top_rounded,
                  size: 20,
                  color: AppColors.byaj,
                ),
                const SizedBox(width: 10),
                const Expanded(
                  child: Text(
                    'Waiting for approval',
                    style: TextStyle(
                      fontWeight: FontWeight.w600,
                      color: AppColors.byaj,
                    ),
                  ),
                ),
                Text(
                  inr(l.waiting),
                  style: const TextStyle(
                    fontWeight: FontWeight.w800,
                    color: AppColors.byaj,
                  ),
                ),
              ],
            ),
          ),
        if (borrower.canCollect && l.emiCollected && l.penaltyStillDue == 0)
          const Padding(
            padding: EdgeInsets.only(top: 10),
            child: Text(
              'Already collected. You can collect again after your lender '
              'approves it.',
              style: TextStyle(fontSize: 13, color: AppColors.textSecondary),
            ),
          )
        else if (borrower.canCollect)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: FilledButton.icon(
              onPressed: () => _collect(context),
              style: FilledButton.styleFrom(backgroundColor: AppColors.success),
              icon: const Icon(Icons.payments_rounded),
              label: const Text('Collect'),
            ),
          ),
      ],
    );
  }
}

class _Box extends StatelessWidget {
  const _Box({required this.children});

  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    margin: const EdgeInsets.only(bottom: 12),
    padding: const EdgeInsets.all(16),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: const Color(0xFFEDEFF5)),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: children,
    ),
  );
}

class _Line extends StatelessWidget {
  const _Line(this.label, this.value, {this.color});

  final String label;
  final String value;
  final Color? color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: AppColors.textMuted)),
        const SizedBox(width: 16),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: TextStyle(fontWeight: FontWeight.w700, color: color),
          ),
        ),
      ],
    ),
  );
}
