import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../core/network/dio_client.dart';
import '../../core/theme/app_colors.dart';
import '../../core/theme/app_theme.dart';
import '../loans/presentation/widgets/loan_card.dart' show loanKindLabel;
import '../loans/presentation/widgets/loan_form_widgets.dart';
import '../payments/domain/payments_repository.dart';
import 'receipt.dart' show ReceiptLender;
import 'receipt_sheet.dart';
import 'statement.dart';
import 'statement_models.dart';

/// Share a statement with the borrower (client requirement R4): one loan, or all their loans.
class StatementSheet extends StatefulWidget {
  const StatementSheet({super.key, this.loanId, this.borrowerId})
    : assert((loanId == null) != (borrowerId == null));

  final String? loanId;
  final String? borrowerId;

  static Future<void> forLoan(BuildContext context, String loanId) =>
      _show(context, StatementSheet(loanId: loanId));

  static Future<void> forBorrower(BuildContext context, String borrowerId) =>
      _show(context, StatementSheet(borrowerId: borrowerId));

  static Future<void> _show(BuildContext context, StatementSheet sheet) =>
      showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => MultiRepositoryProvider(
          providers: [
            RepositoryProvider.value(value: context.read<PaymentsRepository>()),
          ],
          child: _LenderScope(
            lender: ReceiptSheet.lenderOf(context),
            child: sheet,
          ),
        ),
      );

  @override
  State<StatementSheet> createState() => _StatementSheetState();
}

/// Carries the lender into the sheet (its context has no account above it in tests).
class _LenderScope extends InheritedWidget {
  const _LenderScope({required this.lender, required super.child});

  final ReceiptLender lender;

  @override
  bool updateShouldNotify(_LenderScope old) => false;
}

class _StatementSheetState extends State<StatementSheet> {
  Statement? _statement;
  bool _loading = true;
  bool _working = false;
  bool _openOnly = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final repo = context.read<PaymentsRepository>();
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final s = widget.loanId != null
          ? await repo.loanStatement(widget.loanId!)
          : await repo.borrowerStatement(
              widget.borrowerId!,
              openOnly: _openOnly,
            );
      if (mounted) setState(() => _statement = s);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'Could not load the statement. Check your internet.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  ReceiptLender get _lender =>
      context.getInheritedWidgetOfExactType<_LenderScope>()?.lender ??
      ReceiptSheet.lenderOf(context);

  Future<void> _share(Future<void> Function(Statement s) job) async {
    final s = _statement;
    if (s == null) return;
    setState(() {
      _working = true;
      _error = null;
    });
    try {
      await job(s);
    } catch (_) {
      if (mounted) {
        setState(() => _error = 'Could not share the statement. Try again.');
      }
    } finally {
      if (mounted) setState(() => _working = false);
    }
  }

  Future<void> _pdf() => _share((s) async {
    final f = await ReceiptSheet.fonts();
    final bytes = await buildStatementPdf(
      s,
      _lender,
      regular: f.regular,
      bold: f.bold,
      madeAt: DateTime.now(),
    );
    await ReceiptSheet.sharePdf(bytes, statementFileName(s));
  });

  Future<void> _text() =>
      _share((s) => ReceiptSheet.shareText(statementText(s, _lender)));

  @override
  Widget build(BuildContext context) {
    final s = _statement;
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
            widget.borrowerId != null ? 'Account statement' : 'Loan statement',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          if (s != null)
            Text(
              '${s.borrowerName} · as of ${AppTheme.date(s.asOf)}',
              style: const TextStyle(color: AppColors.textMuted),
            ),
          if (widget.borrowerId != null) ...[
            const SizedBox(height: 10),
            SegmentedButton<bool>(
              segments: const [
                ButtonSegment(value: false, label: Text('All loans')),
                ButtonSegment(value: true, label: Text('Open only')),
              ],
              selected: {_openOnly},
              showSelectedIcon: false,
              onSelectionChanged: (v) {
                setState(() => _openOnly = v.first);
                _load();
              },
            ),
          ],
          const SizedBox(height: 12),
          if (_loading && s == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (s != null) ...[
            Container(
              padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(16),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (s.parts.isEmpty)
                    const Text(
                      'No loans to show.',
                      style: TextStyle(color: AppColors.textMuted),
                    )
                  else ...[
                    if (s.forBorrower)
                      AmountLine(
                        label: 'Loans',
                        value: '${s.parts.length} (${s.openLoans} open)',
                      ),
                    AmountLine(
                      label: 'Paid so far',
                      value: inr(s.received),
                      valueColor: AppColors.success,
                    ),
                    AmountLine(label: 'Kishte left', value: inr(s.kishteLeft)),
                    if (s.penaltyLeft > 0)
                      AmountLine(
                        label: 'Penalty left',
                        value: inr(s.penaltyLeft),
                        valueColor: AppColors.danger,
                      ),
                    AmountLine(
                      label: 'Interest left',
                      value: inr(s.interestLeft),
                      valueColor: AppColors.byaj,
                    ),
                    AmountLine(
                      label: 'Total left',
                      value: inr(s.totalLeft),
                      strong: true,
                    ),
                    if (s.forBorrower) ...[
                      const Divider(height: 16),
                      for (final p in s.parts)
                        AmountLine(
                          label: [
                            ?p.loan.loanNumber,
                            loanKindLabel(p.loan),
                          ].join(' · '),
                          value: inr(p.loan.totalOutstanding),
                        ),
                    ],
                  ],
                ],
              ),
            ),
            const SizedBox(height: 8),
            const Text(
              'The PDF has every kisht and every payment, with interest and penalty on their own lines.',
              style: TextStyle(fontSize: 12, color: AppColors.textMuted),
            ),
          ],
          if (_error != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                  if (s == null)
                    TextButton(
                      onPressed: _load,
                      child: const Text('Try again'),
                    ),
                ],
              ),
            ),
          const SizedBox(height: 14),
          SizedBox(
            height: 50,
            child: FilledButton.icon(
              onPressed: s == null || _working || s.parts.isEmpty ? null : _pdf,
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
            onPressed: s == null || _working || s.parts.isEmpty ? null : _text,
            icon: const Icon(Icons.chat_rounded),
            label: const Text('Share as text (WhatsApp)'),
          ),
        ],
      ),
    );
  }
}
