import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../data/models/loan_preview.dart';
import '../../domain/loans_repository.dart';
import '../pages/loan_details_page.dart';
import 'loan_card.dart';

/// "LOANS" card on a borrower's profile: every loan of this borrower.
class BorrowerLoansSection extends StatefulWidget {
  const BorrowerLoansSection({
    super.key,
    required this.borrowerId,
    this.version = 0,
  });

  final String borrowerId;

  /// Change it to load again (e.g. after a new loan was given).
  final int version;

  @override
  State<BorrowerLoansSection> createState() => _BorrowerLoansSectionState();
}

class _BorrowerLoansSectionState extends State<BorrowerLoansSection> {
  List<LoanPreview>? _loans;
  bool _failed = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(BorrowerLoansSection old) {
    super.didUpdateWidget(old);
    if (old.version != widget.version || old.borrowerId != widget.borrowerId) {
      _load();
    }
  }

  Future<void> _load() async {
    setState(() => _failed = false);
    try {
      final page = await context.read<LoansRepository>().listLoans(
        borrowerId: widget.borrowerId,
        limit: 50,
      );
      if (mounted) setState(() => _loans = page.items);
    } catch (_) {
      if (mounted) setState(() => _failed = true);
    }
  }

  Future<void> _open(LoanPreview loan) async {
    await LoanDetailsPage.open(context, loan);
    if (mounted) _load();
  }

  @override
  Widget build(BuildContext context) {
    final loans = _loans;
    final Widget body;
    if (_failed) {
      body = TextButton.icon(
        onPressed: _load,
        icon: const Icon(Icons.refresh_rounded),
        label: const Text('Could not load loans. Tap to try again'),
      );
    } else if (loans == null) {
      body = const Padding(
        padding: EdgeInsets.all(12),
        child: Center(
          child: SizedBox(
            width: 22,
            height: 22,
            child: CircularProgressIndicator(strokeWidth: 2.5),
          ),
        ),
      );
    } else if (loans.isEmpty) {
      body = const Padding(
        padding: EdgeInsets.only(bottom: 6),
        child: Text(
          'No loans yet',
          style: TextStyle(fontSize: 14, color: AppColors.textMuted),
        ),
      );
    } else {
      body = Column(
        children: [
          for (final l in loans) ...[
            LoanCard(loan: l, showBorrower: false, onTap: () => _open(l)),
            const SizedBox(height: 10),
          ],
        ],
      );
    }

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            loans == null || loans.isEmpty
                ? 'LOANS'
                : 'LOANS (${loans.length})',
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 12),
          body,
        ],
      ),
    );
  }
}
