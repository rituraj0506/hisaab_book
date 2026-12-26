import 'package:flutter/material.dart';

import '../../../borrowers/data/models/borrower_model.dart'
    show BorrowerCollector;
import 'popup_card.dart';

/// Borrowers who leave another employee, by name and with whom they are now.
/// Those with nobody are left out; after five only how many more.
class MovingList extends StatelessWidget {
  const MovingList(this.borrowers, {super.key});

  final List<(String, BorrowerCollector?)> borrowers;

  static const _most = 5;

  @override
  Widget build(BuildContext context) {
    final moving = [
      for (final (name, who) in borrowers)
        if (who != null) '$name: now with ${who.name}',
    ];
    return PopupPoints([
      for (final text in moving.take(_most)) (Icons.person_rounded, text),
      if (moving.length > _most)
        (Icons.more_horiz_rounded, 'and ${moving.length - _most} more'),
    ]);
  }
}
