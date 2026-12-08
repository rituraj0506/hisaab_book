import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../loans/data/models/loan_draft.dart';
import '../../../loans/data/models/loan_preview.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../data/models/payment_models.dart';
import '../../domain/payments_repository.dart';

/// Close a loan early: everything left now, with an optional discount on the
/// interest still left (P7). Returns the payment and the closed loan.
class SettleSheet extends StatefulWidget {
  const SettleSheet({super.key, required this.loan, this.newIdempotencyKey});

  final LoanPreview loan;
  final String Function()? newIdempotencyKey;

  static Future<PaymentResult?> show(BuildContext context, LoanPreview loan) =>
      showModalBottomSheet<PaymentResult>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => RepositoryProvider.value(
          value: context.read<PaymentsRepository>(),
          child: SettleSheet(loan: loan),
        ),
      );

  @override
  State<SettleSheet> createState() => _SettleSheetState();
}

class _SettleSheetState extends State<SettleSheet> {
  final _discount = TextEditingController();
  final _note = TextEditingController();
  late final String _key;
  late DateTime _date;
  PaymentMode _mode = PaymentMode.cash;
  SettlementQuote? _quote;
  String? _error;
  bool _loading = true;
  bool _saving = false;

  static String _randomKey() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  @override
  void initState() {
    super.initState();
    _key = (widget.newIdempotencyKey ?? _randomKey)();
    final now = DateTime.now();
    _date = DateTime(now.year, now.month, now.day);
    _load();
  }

  @override
  void dispose() {
    _discount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final q = await context.read<PaymentsRepository>().settlementQuote(
        widget.loan.id!,
        date: _date,
      );
      if (mounted) setState(() => _quote = q);
    } catch (e) {
      if (mounted) {
        setState(
          () => _error = e is ApiException
              ? e.message
              : 'Could not load. Check your internet.',
        );
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  double get _discountValue => parseAmount(_discount.text) ?? 0;

  String? get _problem {
    final q = _quote;
    if (q == null) return null;
    if (_discountValue > q.maxDiscount + 0.001) {
      return 'Discount can be at most ${inr(q.maxDiscount)} (the interest still left)';
    }
    return null;
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final earliest = widget.loan.lastPaymentOn ?? widget.loan.givenOn;
    final picked = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: earliest.isAfter(today) ? today : earliest,
      lastDate: today,
    );
    if (picked == null) return;
    setState(() => _date = picked);
    _load();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final result = await context.read<PaymentsRepository>().settleLoan(
        widget.loan.id!,
        date: _date,
        discount: _discountValue,
        mode: _mode,
        note: _note.text,
        idempotencyKey: _key,
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e is ApiException
            ? e.message
            : 'Could not save. Check your internet and try again.';
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final q = _quote;
    final byaj = widget.loan.kind == LoanKind.byaj;
    final problem = _problem;
    final collect = q == null ? 0.0 : max(0.0, q.total - _discountValue);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      // The form scrolls; the Settle button stays pinned at the bottom above the
      // keyboard, as on the Collect sheet (BUG-15).
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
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
                  const Text(
                    'Settle loan early',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  Text(
                    [
                      ?widget.loan.borrowerName,
                      ?widget.loan.loanNumber,
                    ].join(' · '),
                    style: const TextStyle(color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 14),
                  DateTile(label: 'Settled on', value: _date, onTap: _pickDate),
                  if (_loading && q == null)
                    const Padding(
                      padding: EdgeInsets.all(24),
                      child: Center(child: CircularProgressIndicator()),
                    )
                  else if (q != null) ...[
                    Container(
                      padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          AmountLine(
                            label: 'Principal left',
                            value: inr(q.principal),
                          ),
                          AmountLine(
                            label: byaj
                                ? 'Byaj till this date'
                                : 'Interest left',
                            value: inr(q.interest),
                            valueColor: AppColors.byaj,
                          ),
                          if (q.penalty > 0)
                            AmountLine(
                              label: 'Penalty',
                              value: inr(q.penalty),
                              valueColor: AppColors.danger,
                            ),
                          if (q.charges > 0)
                            AmountLine(label: 'Charges', value: inr(q.charges)),
                          const Divider(height: 16),
                          AmountLine(
                            label: 'Total to close',
                            value: inr(q.total),
                            strong: true,
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(height: 14),
                    const FieldLabel('Discount on interest (optional)'),
                    Wrap(
                      spacing: 8,
                      children: [
                        ActionChip(
                          label: const Text('No discount'),
                          onPressed: () => setState(_discount.clear),
                        ),
                        if (q.maxDiscount > 0)
                          ActionChip(
                            label: Text(
                              'All ${byaj ? 'byaj' : 'interest'} ${inr(q.maxDiscount)}',
                            ),
                            onPressed: () => setState(
                              () => _discount.text = plainNumber(q.maxDiscount),
                            ),
                          ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _discount,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      inputFormatters: moneyFormatters,
                      onChanged: (_) => setState(() {}),
                      decoration: InputDecoration(
                        labelText: 'Discount',
                        prefixText: '₹ ',
                        helperText:
                            'Up to ${inr(q.maxDiscount)}. Principal, penalty and charges are not discounted.',
                        helperMaxLines: 2,
                        errorText: problem,
                      ),
                    ),
                    const SizedBox(height: 12),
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
                        counterText: '',
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
          DecoratedBox(
            decoration: const BoxDecoration(
              color: Colors.white,
              border: Border(top: BorderSide(color: Color(0xFFEDEFF5))),
            ),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 10),
                      child: Text(
                        _error!,
                        style: const TextStyle(
                          color: AppColors.danger,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                  SizedBox(
                    height: 52,
                    child: FilledButton(
                      onPressed:
                          q != null && problem == null && !_saving && !_loading
                          ? _save
                          : null,
                      style: FilledButton.styleFrom(
                        backgroundColor: AppColors.success,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                        ),
                      ),
                      child: _saving
                          ? const SizedBox(
                              width: 22,
                              height: 22,
                              child: CircularProgressIndicator(
                                strokeWidth: 2.5,
                                color: Colors.white,
                              ),
                            )
                          : Text(
                              q == null
                                  ? 'Settle'
                                  : 'Collect ${inr(collect)} and close loan',
                              style: const TextStyle(
                                fontSize: 16,
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
