import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../borrowers/presentation/widgets/borrower_form_section.dart';
import '../../data/models/loan_asset.dart';
import 'loan_form_widgets.dart';

/// "Assigned to": the lender's own business or a dealer typed by hand
/// (client requirement, 16 Dec 2026). No saved list of dealers at entry.
/// Used on Give loan and on the loan page's edit sheet.
class AssignedToFields extends StatelessWidget {
  const AssignedToFields({
    super.key,
    required this.dealerChosen,
    required this.onDealerChosen,
    required this.dealerName,
  });

  /// false = [kOwnBusiness], true = Other (a dealer).
  final bool dealerChosen;
  final ValueChanged<bool> onDealerChosen;
  final TextEditingController dealerName;

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ChoiceRow<bool>(
          key: const Key('assigned-to-choice'),
          options: const {false: kOwnBusiness, true: 'Other'},
          selected: dealerChosen,
          onSelected: onDealerChosen,
        ),
        if (dealerChosen) ...[
          const SizedBox(height: 12),
          BorrowerField(
            key: const Key('dealer-name'),
            controller: dealerName,
            label: 'Dealer name',
            hint: 'e.g. Sharma Motors',
            required: true,
            icon: Icons.storefront_rounded,
            textCapitalization: TextCapitalization.words,
            inputFormatters: [LengthLimitingTextInputFormatter(60)],
            valid: dealerName.text.trim().isNotEmpty,
          ),
        ],
      ],
    );
  }
}
