import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../data/models/staff_models.dart';
import '../../domain/staff_repository.dart';
import '../widgets/staff_loader.dart';
import 'staff_borrower_page.dart';

/// The employee's borrowers: all, due today, or late (most days late first).
class StaffBorrowersPage extends StatefulWidget {
  const StaffBorrowersPage({super.key, required this.view});

  final StaffView view;

  static Future<void> open(BuildContext context, StaffView view) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(builder: (_) => StaffBorrowersPage(view: view)),
      );

  @override
  State<StaffBorrowersPage> createState() => _StaffBorrowersPageState();
}

class _StaffBorrowersPageState extends State<StaffBorrowersPage> {
  final _loader = GlobalKey<StaffLoaderState<List<StaffBorrower>>>();
  String _query = '';

  /// Overdue: the section shown (null = every late borrower).
  LateDays? _days;

  Future<void> _open(StaffBorrower b) async {
    await StaffBorrowerPage.open(context, b);
    await _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final (title, empty) = switch (widget.view) {
      StaffView.all => ('My borrowers', 'No borrowers assigned yet'),
      StaffView.today => ('Due today', 'Nothing is due today'),
      StaffView.overdue => ('Overdue', 'Nobody is late'),
    };
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text(title)),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: TextField(
              onChanged: (q) => setState(() => _query = q),
              textInputAction: TextInputAction.search,
              decoration: const InputDecoration(
                hintText: 'Search by name, mobile or village',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          Expanded(
            child: StaffLoader<List<StaffBorrower>>(
              key: _loader,
              load: () =>
                  context.read<StaffRepository>().getBorrowers(widget.view),
              builder: (context, all) {
                final sections = widget.view == StaffView.overdue
                    ? [
                        for (final d in LateDays.values)
                          if (all.any((b) => d.has(b.late.days))) d,
                      ]
                    : const <LateDays>[];
                // Empty after a payment or a new day: back to all.
                final days = sections.contains(_days) ? _days : null;
                final list = all
                    .where(
                      (b) =>
                          b.matches(_query) &&
                          (days == null || days.has(b.late.days)),
                    )
                    .toList();
                final view = ListView.separated(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
                  itemCount: list.isEmpty ? 1 : list.length,
                  separatorBuilder: (_, _) => const SizedBox(height: 10),
                  itemBuilder: (context, i) => list.isEmpty
                      ? Padding(
                          padding: const EdgeInsets.only(top: 80),
                          child: Text(
                            all.isEmpty ? empty : 'No match for "$_query"',
                            textAlign: TextAlign.center,
                            style: const TextStyle(color: AppColors.textMuted),
                          ),
                        )
                      : _Tile(borrower: list[i], onTap: () => _open(list[i])),
                );
                if (sections.length < 2) return view;
                Widget chip(LateDays? d, String label, int count) => Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    label: Text('$label ($count)'),
                    selected: d == days,
                    onSelected: (_) => setState(() => _days = d),
                  ),
                );
                return Column(
                  children: [
                    SingleChildScrollView(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.fromLTRB(16, 6, 8, 0),
                      child: Row(
                        children: [
                          chip(null, 'All', all.length),
                          for (final d in sections)
                            chip(
                              d,
                              d.label,
                              all.where((b) => d.has(b.late.days)).length,
                            ),
                        ],
                      ),
                    ),
                    Expanded(child: view),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

/// Days late in sections, the same as the lender's.
enum LateDays {
  d30('1–30 days', 1, 30),
  d60('31–60 days', 31, 60),
  d90('61–90 days', 61, 90),
  d180('91–180 days', 91, 180),
  more('180+ days', 181, null);

  const LateDays(this.label, this.from, this.to);

  final String label;
  final int from;
  final int? to;

  bool has(int days) => days >= from && (to == null || days <= to!);
}

class _Tile extends StatelessWidget {
  const _Tile({required this.borrower, required this.onTap});

  final StaffBorrower borrower;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final b = borrower;
    final late = b.late;
    Widget line(String text, Color color) => Text(
      text,
      style: TextStyle(fontSize: 13, fontWeight: FontWeight.w700, color: color),
    );
    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16)),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
        leading: CircleAvatar(
          backgroundColor: AppColors.primarySoft,
          child: Text(
            AppTheme.initials(b.name),
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.primary,
            ),
          ),
        ),
        title: Text(
          b.name,
          style: const TextStyle(fontWeight: FontWeight.w600),
        ),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              b.village ?? '+91 ${b.mobile}',
              style: const TextStyle(
                fontSize: 12.5,
                color: AppColors.textMuted,
              ),
            ),
            if (late.amount > 0)
              line(
                'Late ${inr(late.amount)} · ${daysText(late.days)}',
                AppColors.danger,
              ),
            if (b.dueToday > 0)
              line('Due today ${inr(b.dueToday)}', AppColors.success),
            if (b.waiting > 0)
              line(
                'Collected ${inr(b.waiting)}, waiting for approval',
                AppColors.byaj,
              ),
            if (late.amount == 0 && b.dueToday == 0)
              Text(
                b.openLoans == 0
                    ? 'No open loan'
                    : b.nextDueOn == null
                    ? 'Nothing due now'
                    : 'Next due ${AppTheme.date(b.nextDueOn!)}',
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.textSecondary,
                ),
              ),
          ],
        ),
        trailing: const Icon(Icons.chevron_right_rounded),
      ),
    );
  }
}

/// "1 day", "14 days".
String daysText(int n) => '$n ${n == 1 ? 'day' : 'days'}';
