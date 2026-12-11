import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../borrowers/presentation/widgets/borrower_form_section.dart';
import '../../data/models/loan_asset.dart';

/// What the loan is for + vehicle / chassis number + details. Used on Give loan
/// and on the loan page's "Edit purpose & vehicle" sheet. The vehicle number may
/// be left empty: it often comes 1–2 months later (owner, 11 Dec 2026).
class LoanPurposeFields extends StatelessWidget {
  const LoanPurposeFields({
    super.key,
    required this.purpose,
    required this.onPurpose,
    required this.purposeOther,
    required this.vehicleNumber,
    required this.chassisNumber,
    required this.details,
    this.problem,
  });

  final LoanPurpose? purpose;

  /// null = not chosen (tapping the chosen chip again clears it).
  final ValueChanged<LoanPurpose?> onPurpose;
  final TextEditingController purposeOther;
  final TextEditingController vehicleNumber;
  final TextEditingController chassisNumber;
  final TextEditingController details;

  /// A number the server would refuse, shown under the fields.
  final String? problem;

  static final _numberFormatters = <TextInputFormatter>[
    FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9 \-]')),
    LengthLimitingTextInputFormatter(30),
  ];

  @override
  Widget build(BuildContext context) {
    final vehicle = purpose?.vehicle ?? false;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final p in LoanPurpose.values)
              ChoiceChip(
                label: Text(p.label),
                selected: purpose == p,
                onSelected: (_) => onPurpose(purpose == p ? null : p),
              ),
          ],
        ),
        const SizedBox(height: 12),
        if (purpose == LoanPurpose.other)
          BorrowerField(
            controller: purposeOther,
            label: 'What is it for?',
            hint: 'e.g. Sewing machine',
            icon: Icons.edit_note_rounded,
            textCapitalization: TextCapitalization.sentences,
            inputFormatters: [LengthLimitingTextInputFormatter(40)],
          ),
        BorrowerField(
          controller: vehicleNumber,
          label: 'Vehicle number',
          hint: 'UP 32 AB 1234',
          icon: Icons.directions_car_rounded,
          helper: vehicle
              ? 'Not got it yet? Leave empty, add it later.'
              : 'Optional',
          textCapitalization: TextCapitalization.characters,
          inputFormatters: _numberFormatters,
        ),
        BorrowerField(
          controller: chassisNumber,
          label: 'Chassis number',
          hint: 'Optional',
          icon: Icons.qr_code_rounded,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: _numberFormatters,
        ),
        BorrowerField(
          controller: details,
          label: 'Details',
          hint: 'Model, battery / motor serial … (optional)',
          icon: Icons.notes_rounded,
          maxLines: 2,
          inputFormatters: [LengthLimitingTextInputFormatter(200)],
        ),
        if (problem != null)
          Padding(
            padding: const EdgeInsets.only(top: 2, bottom: 6),
            child: Text(
              problem!,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
      ],
    );
  }
}
