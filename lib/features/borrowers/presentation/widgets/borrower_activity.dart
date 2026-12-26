import 'package:flutter/material.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/borrower_model.dart';

/// "Activity" card on the profile: edits, delete and restore, newest first,
/// ending with when the borrower was added.
class BorrowerActivity extends StatelessWidget {
  const BorrowerActivity({
    super.key,
    required this.borrower,
    this.loading = false,
  });

  final BorrowerModel borrower;

  /// Full history is still loading (the list copy has none).
  final bool loading;

  @override
  Widget build(BuildContext context) {
    final entries = borrower.history;
    final created = borrower.createdAt;
    final rows = <Widget>[
      for (var i = 0; i < entries.length; i++)
        _EntryRow(
          entry: entries[i],
          last: i == entries.length - 1 && created == null,
        ),
      if (created != null)
        _Row(
          icon: Icons.person_add_alt_1_rounded,
          color: AppColors.textSecondary,
          title: borrower.addedBy == null
              ? 'Borrower added'
              : 'Added by ${borrower.addedBy!.name}',
          time: created,
          last: true,
        ),
    ];

    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'ACTIVITY',
            style: TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w700,
              color: AppColors.textSecondary,
              letterSpacing: 0.2,
            ),
          ),
          const SizedBox(height: 12),
          if (loading)
            const Padding(
              padding: EdgeInsets.symmetric(vertical: 16),
              child: Center(
                child: SizedBox(
                  width: 22,
                  height: 22,
                  child: CircularProgressIndicator(strokeWidth: 2.5),
                ),
              ),
            )
          else if (rows.isEmpty)
            const Padding(
              padding: EdgeInsets.only(bottom: 8),
              child: Text(
                'No changes yet',
                style: TextStyle(fontSize: 14, color: AppColors.textMuted),
              ),
            )
          else
            ...rows,
        ],
      ),
    );
  }
}

class _EntryRow extends StatelessWidget {
  const _EntryRow({required this.entry, required this.last});

  final BorrowerHistoryEntry entry;
  final bool last;

  @override
  Widget build(BuildContext context) {
    final (icon, color, title) = switch (entry.action) {
      BorrowerHistoryAction.updated => (
        Icons.edit_outlined,
        AppColors.primary,
        'Details updated',
      ),
      BorrowerHistoryAction.deleted => (
        Icons.delete_outline_rounded,
        AppColors.danger,
        'Deleted',
      ),
      BorrowerHistoryAction.restored => (
        Icons.restore_rounded,
        AppColors.success,
        'Restored',
      ),
    };
    return _Row(
      icon: icon,
      color: color,
      title: title,
      time: entry.at,
      last: last,
      changes: entry.changes,
    );
  }
}

/// One timeline row: dot + line on the left, text on the right.
class _Row extends StatelessWidget {
  const _Row({
    required this.icon,
    required this.color,
    required this.title,
    required this.time,
    required this.last,
    this.changes = const [],
  });

  final IconData icon;
  final Color color;
  final String title;
  final DateTime time;
  final bool last;
  final List<BorrowerChange> changes;

  @override
  Widget build(BuildContext context) {
    return IntrinsicHeight(
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          SizedBox(
            width: 32,
            child: Column(
              children: [
                Container(
                  width: 32,
                  height: 32,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.1),
                    shape: BoxShape.circle,
                  ),
                  child: Icon(icon, size: 16, color: color),
                ),
                if (!last)
                  Expanded(
                    child: Container(
                      width: 1.5,
                      margin: const EdgeInsets.symmetric(vertical: 4),
                      color: const Color(0xFFE6E8F0),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(top: 5, bottom: last ? 4 : 16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.baseline,
                    textBaseline: TextBaseline.alphabetic,
                    children: [
                      Expanded(
                        child: Text(
                          title,
                          style: const TextStyle(
                            fontSize: 14,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        AppTheme.dateTime(time),
                        style: const TextStyle(
                          fontSize: 11.5,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                  for (final c in changes) ...[
                    const SizedBox(height: 4),
                    _ChangeLine(change: c),
                  ],
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// "City  Rampur → Sitapur"
class _ChangeLine extends StatelessWidget {
  const _ChangeLine({required this.change});

  final BorrowerChange change;

  @override
  Widget build(BuildContext context) {
    const muted = TextStyle(fontSize: 12.5, color: AppColors.textMuted);
    return Text.rich(
      TextSpan(
        style: const TextStyle(fontSize: 12.5, color: AppColors.textSecondary),
        children: [
          TextSpan(
            text: '${change.label}  ',
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
          if (change.from == null)
            const TextSpan(text: 'added ', style: muted)
          else ...[
            TextSpan(
              text: change.from,
              style: const TextStyle(decoration: TextDecoration.lineThrough),
            ),
            // An icon, not the "→" character: some phone fonts lack it.
            const WidgetSpan(
              alignment: PlaceholderAlignment.middle,
              child: Padding(
                padding: EdgeInsets.symmetric(horizontal: 6),
                child: Icon(
                  Icons.arrow_forward_rounded,
                  size: 13,
                  color: AppColors.textMuted,
                ),
              ),
            ),
          ],
          TextSpan(
            text: change.to ?? 'removed',
            style: change.to == null ? muted : null,
          ),
        ],
      ),
    );
  }
}
