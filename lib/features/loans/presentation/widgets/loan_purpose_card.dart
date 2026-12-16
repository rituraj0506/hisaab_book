import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/loan_draft.dart';
import '../../data/models/loan_preview.dart';
import '../../domain/loans_repository.dart';
import 'loan_form_widgets.dart';
import 'assigned_to_fields.dart';
import 'loan_purpose_fields.dart';

/// Loan page: what the loan is for, the vehicle / chassis number (or "Number
/// pending · N days"), details, Edit, and the change history. Money is never
/// edited here (decision P8); only these fields.
class LoanPurposeCard extends StatelessWidget {
  const LoanPurposeCard({
    super.key,
    required this.loan,
    required this.onChanged,
  });

  final LoanPreview loan;

  /// The loan after an edit (with its new history and any warnings).
  final ValueChanged<LoanPreview> onChanged;

  bool get _editable => loan.id != null && loan.status != LoanStatus.cancelled;

  Future<void> _edit(BuildContext context) async {
    final messenger = ScaffoldMessenger.of(context);
    final updated = await AssetEditSheet.show(context, loan);
    if (updated == null) return;
    onChanged(updated);
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(
            updated.warnings.isEmpty
                ? 'Saved'
                : updated.warnings.map((w) => w.message).join('\n'),
          ),
          persist: false,
          duration: Duration(seconds: updated.warnings.isEmpty ? 3 : 8),
        ),
      );
  }

  @override
  Widget build(BuildContext context) {
    final l = loan;
    final a = l.asset;
    final nothing = l.purpose == null && a == null;
    if (nothing && !_editable) return const SizedBox.shrink();

    // Material (not a coloured box) so the history tile's tap ripple shows.
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(20),
        side: BorderSide(
          color: l.numberPending ? AppColors.byajBar : const Color(0xFFEDEFF5),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 12, 8, 10),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                const Expanded(
                  child: Text(
                    'WHAT FOR',
                    style: TextStyle(
                      fontSize: 12.5,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textSecondary,
                      letterSpacing: 0.3,
                    ),
                  ),
                ),
                if (_editable && !nothing)
                  TextButton.icon(
                    onPressed: () => _edit(context),
                    icon: const Icon(Icons.edit_rounded, size: 16),
                    label: const Text('Edit'),
                  ),
              ],
            ),
            if (nothing)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 4),
                child: OutlinedButton.icon(
                  onPressed: () => _edit(context),
                  icon: const Icon(Icons.add_rounded),
                  label: const Text('Add purpose / vehicle number'),
                ),
              )
            else
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (l.purposeLabel != null)
                      AmountLine(label: 'Purpose', value: l.purposeLabel!),
                    if ((a?.vehicleNumber ?? '').isNotEmpty)
                      AmountLine(
                        label: 'Vehicle number',
                        value: a!.vehicleNumber!,
                        strong: true,
                      )
                    else if (l.numberPending)
                      Padding(
                        padding: const EdgeInsets.symmetric(vertical: 4),
                        child: Row(
                          children: [
                            const Icon(
                              Icons.pending_actions_rounded,
                              size: 18,
                              color: AppColors.byaj,
                            ),
                            const SizedBox(width: 6),
                            Expanded(
                              child: Text(
                                l.numberPendingText,
                                key: const Key('number-pending'),
                                style: const TextStyle(
                                  color: AppColors.byaj,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                            TextButton(
                              onPressed: _editable
                                  ? () => _edit(context)
                                  : null,
                              child: const Text('Add number'),
                            ),
                          ],
                        ),
                      ),
                    if ((a?.chassisNumber ?? '').isNotEmpty)
                      AmountLine(
                        label: 'Chassis number',
                        value: a!.chassisNumber!,
                      ),
                    if ((a?.details ?? '').isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4, bottom: 2),
                        child: Text(
                          a!.details!,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            if (l.assetHistory.isNotEmpty) _History(entries: l.assetHistory),
          ],
        ),
      ),
    );
  }
}

class _History extends StatelessWidget {
  const _History({required this.entries});

  final List<AssetHistoryEntry> entries;

  @override
  Widget build(BuildContext context) {
    return Theme(
      data: Theme.of(context).copyWith(dividerColor: Colors.transparent),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.only(right: 8),
        childrenPadding: const EdgeInsets.only(right: 8, bottom: 6),
        title: Text(
          'Changes (${entries.length})',
          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w700),
        ),
        children: [
          for (final e in entries)
            for (final c in e.changes)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 3),
                child: Text(
                  '${AppTheme.date(e.at)} · ${c.label}: ${c.show(c.from)} → ${c.show(c.to)}',
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
        ],
      ),
    );
  }
}

/// Edit purpose / vehicle / chassis / details of a saved loan. Sends only what
/// changed (an emptied field is sent as null = remove). Returns the loan after.
class AssetEditSheet extends StatefulWidget {
  const AssetEditSheet({super.key, required this.loan});

  final LoanPreview loan;

  static Future<LoanPreview?> show(BuildContext context, LoanPreview loan) =>
      showModalBottomSheet<LoanPreview>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => RepositoryProvider.value(
          value: context.read<LoansRepository>(),
          child: AssetEditSheet(loan: loan),
        ),
      );

  @override
  State<AssetEditSheet> createState() => _AssetEditSheetState();
}

class _AssetEditSheetState extends State<AssetEditSheet> {
  late bool _dealerChosen = (widget.loan.assignedTo ?? '').trim().isNotEmpty;
  late final _dealer = TextEditingController(
    text: widget.loan.assignedTo ?? '',
  );
  late LoanPurpose? _purpose = widget.loan.purpose;
  late final _other = TextEditingController(
    text: widget.loan.purposeOther ?? '',
  );
  late final _vehicle = TextEditingController(
    text: widget.loan.asset?.vehicleNumber ?? '',
  );
  late final _chassis = TextEditingController(
    text: widget.loan.asset?.chassisNumber ?? '',
  );
  late final _details = TextEditingController(
    text: widget.loan.asset?.details ?? '',
  );
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    for (final c in [_dealer, _other, _vehicle, _chassis, _details]) {
      c.addListener(() => setState(() {}));
    }
  }

  @override
  void dispose() {
    for (final c in [_dealer, _other, _vehicle, _chassis, _details]) {
      c.dispose();
    }
    super.dispose();
  }

  /// The same checks as the form / server, through a draft.
  String? get _problem =>
      LoanDraft(
        givenOn: DateTime.now(),
        vehicleNumber: _vehicle.text,
        chassisNumber: _chassis.text,
      ).assetProblem ??
      (_dealerChosen && _dealer.text.trim().isEmpty
          ? 'Enter the dealer name'
          : null);

  /// Only the fields that changed; an emptied one is null (remove).
  Map<String, dynamic> get _changes {
    final l = widget.loan;
    String? v(TextEditingController c) =>
        c.text.trim().isEmpty ? null : c.text.trim();
    final out = <String, dynamic>{};
    final dealer = _dealerChosen ? v(_dealer) : null;
    if (dealer != ((l.assignedTo ?? '').trim().isEmpty ? null : l.assignedTo)) {
      out['assignedTo'] = dealer;
    }
    if (_purpose != l.purpose) out['purpose'] = _purpose?.api;
    if (_purpose == LoanPurpose.other && v(_other) != (l.purposeOther)) {
      out['purposeOther'] = v(_other);
    }
    if (cleanNumber(_vehicle.text) != cleanNumber(l.asset?.vehicleNumber)) {
      out['vehicleNumber'] = v(_vehicle);
    }
    if (cleanNumber(_chassis.text) != cleanNumber(l.asset?.chassisNumber)) {
      out['chassisNumber'] = v(_chassis);
    }
    if (v(_details) != (l.asset?.details)) out['details'] = v(_details);
    return out;
  }

  Future<void> _save() async {
    final changes = _changes;
    if (changes.isEmpty) {
      Navigator.pop(context);
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final updated = await context.read<LoansRepository>().updateAsset(
        widget.loan.id!,
        changes,
      );
      if (mounted) Navigator.pop(context, updated);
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
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Flexible(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const Text(
                    'Assigned to, purpose & vehicle',
                    style: TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
                  ),
                  const Text(
                    'Only these change. The loan\'s amounts never change.',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                  const SizedBox(height: 14),
                  const FieldLabel('Assigned to'),
                  AssignedToFields(
                    dealerChosen: _dealerChosen,
                    onDealerChosen: (v) => setState(() => _dealerChosen = v),
                    dealerName: _dealer,
                  ),
                  const SizedBox(height: 14),
                  const FieldLabel('What is the loan for?'),
                  LoanPurposeFields(
                    purpose: _purpose,
                    onPurpose: (p) => setState(() => _purpose = p),
                    purposeOther: _other,
                    vehicleNumber: _vehicle,
                    chassisNumber: _chassis,
                    details: _details,
                    problem: problem,
                  ),
                ],
              ),
            ),
          ),
          // Pinned above the keyboard, as on the Collect / Settle sheets.
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                SizedBox(
                  height: 50,
                  child: FilledButton(
                    onPressed: _saving || problem != null ? null : _save,
                    child: _saving
                        ? const SizedBox(
                            width: 22,
                            height: 22,
                            child: CircularProgressIndicator(
                              strokeWidth: 2.5,
                              color: Colors.white,
                            ),
                          )
                        : const Text(
                            'Save',
                            style: TextStyle(
                              fontSize: 16,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
