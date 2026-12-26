import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../data/models/employee_model.dart';
import '../../data/models/late_borrower_model.dart';
import '../../domain/employees_repository.dart';
import '../widgets/moving_list.dart';
import '../widgets/panel_widgets.dart';
import '../widgets/popup_card.dart';
import 'employees_page.dart' show borrowersText;

String _days(int n) => '$n ${n == 1 ? 'day' : 'days'}';

/// Late borrowers in sections (1–30, 31–60, 61–90 … days): give a whole
/// section, or some of it, to one employee.
class AssignByLatePage extends StatefulWidget {
  const AssignByLatePage({super.key});

  static Future<void> open(BuildContext context) => Navigator.of(context)
      .push(MaterialPageRoute<void>(builder: (_) => const AssignByLatePage()));

  @override
  State<AssignByLatePage> createState() => _AssignByLatePageState();
}

class _AssignByLatePageState extends State<AssignByLatePage> {
  /// Null while loading.
  List<LateSection>? _sections;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    try {
      final sections = await context
          .read<EmployeesRepository>()
          .getLateSections();
      if (!mounted) return;
      setState(() {
        _sections = sections;
        _error = null;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _sections = null; // never old names under a failed reload
        _error = e.toString();
      });
    }
  }

  Future<void> _open(LateSection section) async {
    final done = await Navigator.of(context).push<String>(
      MaterialPageRoute(builder: (_) => _SectionPage(section: section)),
    );
    if (!mounted) return;
    if (done != null) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(content: Text(done), backgroundColor: AppColors.success),
        );
    }
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final sections = _sections;
    return Scaffold(
      backgroundColor: AppColors.background,
      body: sections == null
          ? Column(
              children: [
                const PanelHeader(
                  title: 'Assign by days late',
                  subtitle: 'Give a section to one employee',
                ),
                Expanded(
                  child: _error == null
                      ? const BorrowersSkeleton()
                      : BorrowersErrorState(message: _error, onRetry: _load),
                ),
              ],
            )
          : RefreshIndicator(onRefresh: _load, child: _list(sections)),
    );
  }

  Widget _list(List<LateSection> sections) {
    final nobody = sections.every((s) => s.borrowers.isEmpty);
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        PanelHeader(
          title: 'Assign by days late',
          subtitle: 'Give a section to one employee',
          child: nobody ? null : _LateSummary(sections: sections),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (nobody)
                const Padding(
                  padding: EdgeInsets.symmetric(vertical: 72),
                  child: Column(
                    children: [
                      Icon(
                        Icons.verified_rounded,
                        size: 56,
                        color: AppColors.success,
                      ),
                      SizedBox(height: 12),
                      Text(
                        'Nobody is late',
                        style: TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                )
              else ...[
                for (final s in sections) ...[
                  _SectionCard(
                    section: s,
                    onTap: s.borrowers.isEmpty ? null : () => _open(s),
                  ),
                  const SizedBox(height: 12),
                ],
                const Padding(
                  padding: EdgeInsets.all(4),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.info_outline_rounded,
                        size: 17,
                        color: AppColors.textMuted,
                      ),
                      SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'Borrowers stay with the employee until you change '
                          'it, also when their days late change.',
                          style: TextStyle(
                            fontSize: 12.5,
                            height: 1.4,
                            color: AppColors.textMuted,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

/// All late money, and how it is spread over the sections.
class _LateSummary extends StatelessWidget {
  const _LateSummary({required this.sections});

  final List<LateSection> sections;

  @override
  Widget build(BuildContext context) {
    final all = [for (final s in sections) ...s.borrowers];
    final free = all.where((b) => b.collector == null).length;
    final paise = all.fold<int>(0, (t, b) => t + (b.lateAmount * 100).round());
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const Text(
          'Late in all',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: AppColors.textMuted,
          ),
        ),
        Row(
          children: [
            Expanded(
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  inr(paise / 100),
                  style: const TextStyle(
                    fontSize: 27,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.5,
                    color: AppColors.danger,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 12),
            Text(
              borrowersText(all.length),
              style: const TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: AppColors.textSecondary,
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        PanelBar([
          for (final s in sections) (s.borrowers.length, lateTone(s.key)),
        ]),
        const SizedBox(height: 10),
        Text(
          free == 0
              ? 'Every late borrower has an employee'
              : '$free of ${all.length} without an employee',
          style: TextStyle(
            fontSize: 12.5,
            fontWeight: FontWeight.w600,
            color: free == 0 ? AppColors.success : AppColors.byaj,
          ),
        ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.section, required this.onTap});

  final LateSection section;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final s = section;
    final tone = lateTone(s.key);
    if (s.borrowers.isEmpty) {
      const style = TextStyle(fontSize: 13.5, color: AppColors.textMuted);
      return Container(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 13),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Expanded(child: Text('${s.label} late', style: style)),
            const Text('Nobody', style: style),
          ],
        ),
      );
    }
    return PanelCard(
      onTap: onTap,
      accent: tone,
      padding: const EdgeInsets.fromLTRB(19, 14, 12, 14),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  '${s.label} late',
                  style: TextStyle(
                    fontSize: 16.5,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.2,
                    color: tone,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  '${borrowersText(s.borrowers.length)} · '
                  '${inr(s.lateAmount)} late',
                  style: const TextStyle(
                    fontSize: 13.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 10),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [
                    for (final (who, n) in s.holders)
                      PanelChip.holder(
                        name: who?.name,
                        active: who?.active ?? true,
                        count: n,
                      ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
        ],
      ),
    );
  }
}

/// One section, everybody ticked. Closes with the message when assigned.
class _SectionPage extends StatefulWidget {
  const _SectionPage({required this.section});

  final LateSection section;

  @override
  State<_SectionPage> createState() => _SectionPageState();
}

class _SectionPageState extends State<_SectionPage> {
  List<LateBorrower> get _all => widget.section.borrowers;
  late final _picked = {for (final b in _all) b.id};
  bool _saving = false;

  Future<void> _assign() async {
    final picked = _all.where((b) => _picked.contains(b.id)).toList();
    final e = await showModalBottomSheet<EmployeeModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _PickEmployeeSheet(picked: picked),
    );
    if (e == null || !mounted) return;
    // Those already with this employee stay as they are.
    final giving = picked.where((b) => b.collector?.id != e.id).toList();
    final already = picked.length - giving.length;
    final moving = giving.where((b) => b.collector != null).length;
    if (moving > 0) {
      final ok = await PopupCard.confirm(
        context,
        icon: Icons.swap_horiz_rounded,
        title: 'Move from other employees?',
        message:
            'With another employee now: $moving of ${giving.length}. They '
            'will move to ${e.name}, and the other employee will no longer '
            'see them.',
        action: 'Move',
        children: [
          MovingList([for (final b in giving) (b.name, b.collector)]),
        ],
      );
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      await context.read<EmployeesRepository>().assignBorrowers([
        for (final b in giving) b.id,
      ], employeeId: e.id);
      if (mounted) {
        Navigator.pop(
          context,
          '${borrowersText(giving.length)} assigned to ${e.name}'
          '${already > 0 ? ' · $already already with them' : ''}',
        );
      }
    } catch (error) {
      if (!mounted) return;
      setState(() => _saving = false);
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(
          SnackBar(
            content: Text(error.toString()),
            backgroundColor: AppColors.danger,
          ),
        );
    }
  }

  @override
  Widget build(BuildContext context) {
    final everyone = _picked.length == _all.length;
    final s = widget.section;
    final tone = lateTone(s.key);
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            PanelHeader(
              title: '${s.label} late',
              subtitle:
                  '${borrowersText(_all.length)} · ${inr(s.lateAmount)} late',
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_picked.length} of ${_all.length} selected',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                  FilledButton.tonal(
                    style: FilledButton.styleFrom(
                      minimumSize: const Size(0, 40),
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      backgroundColor: AppColors.primarySoft,
                      foregroundColor: AppColors.primary,
                    ),
                    onPressed: _saving
                        ? null
                        : () => setState(
                            () => everyone
                                ? _picked.clear()
                                : _picked.addAll(_all.map((b) => b.id)),
                          ),
                    child: Text(everyone ? 'Clear all' : 'Select all'),
                  ),
                ],
              ),
            ),
            Expanded(
              child: ListView.separated(
                padding: const EdgeInsets.fromLTRB(16, 14, 16, 20),
                itemCount: _all.length,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (_, i) {
                  final b = _all[i];
                  return PickCard(
                    name: b.name,
                    line: [
                      b.village ?? '+91 ${b.mobile}',
                      if (b.lateLoans > 1) '${b.lateLoans} late loans',
                    ].join(' · '),
                    picked: _picked.contains(b.id),
                    onChanged: _saving
                        ? null
                        : (on) => setState(
                            () => on ? _picked.add(b.id) : _picked.remove(b.id),
                          ),
                    chips: [
                      PanelChip.holder(
                        name: b.collector?.name,
                        active: b.collector?.active ?? true,
                      ),
                    ],
                    trailing: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(
                          inr(b.lateAmount),
                          style: const TextStyle(
                            fontSize: 15.5,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 6),
                        PanelChip(
                          text: '${_days(b.days)} late',
                          color: tone,
                          back: tone.withValues(alpha: 0.1),
                        ),
                      ],
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        bottomNavigationBar: PanelButtonBar(
          label: _picked.isEmpty
              ? 'Select borrowers'
              : 'Assign ${borrowersText(_picked.length)}',
          saving: _saving,
          onPressed: _picked.isEmpty ? null : _assign,
        ),
      ),
    );
  }
}

/// The employees who can log in; closes with the chosen one.
class _PickEmployeeSheet extends StatefulWidget {
  const _PickEmployeeSheet({required this.picked});

  final List<LateBorrower> picked;

  @override
  State<_PickEmployeeSheet> createState() => _PickEmployeeSheetState();
}

class _PickEmployeeSheetState extends State<_PickEmployeeSheet> {
  /// Null while loading.
  List<EmployeeModel>? _employees;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final list = await context.read<EmployeesRepository>().getEmployees();
      if (!mounted) return;
      setState(() => _employees = list.items.where((e) => e.active).toList());
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  /// How many of the ticked borrowers are with [e] already.
  int _with(EmployeeModel e) =>
      widget.picked.where((b) => b.collector?.id == e.id).length;

  Widget _row(EmployeeModel e) {
    final has = _with(e);
    final all = has == widget.picked.length;
    return Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Material(
        color: has > 0 ? AppColors.primarySoft : const Color(0xFFF8F9FC),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(18),
          side: BorderSide(
            color: has > 0 ? AppColors.primaryBorder : const Color(0xFFE6E8F0),
          ),
        ),
        clipBehavior: Clip.antiAlias,
        child: ListTile(
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 14,
            vertical: 4,
          ),
          leading: EmployeeAvatar(name: e.name, size: 44),
          title: Text(
            e.name,
            style: const TextStyle(
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          subtitle: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                [
                  ?e.designation,
                  'Has ${borrowersText(e.borrowers)}',
                ].join(' · '),
                style: const TextStyle(color: AppColors.textSecondary),
              ),
              if (has > 0)
                Text(
                  all
                      ? 'Already assigned to ${e.name}'
                      : '$has of these ${widget.picked.length} already '
                            'assigned to ${e.name}',
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
            ],
          ),
          trailing: all
              ? const Icon(Icons.check_circle_rounded, color: AppColors.primary)
              : const Icon(Icons.chevron_right_rounded),
          // All of them are there already: nothing to do.
          onTap: all ? null : () => Navigator.pop(context, e),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final employees = _employees;
    final picked = widget.picked;
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Center(
            child: Container(
              width: 40,
              height: 4,
              decoration: BoxDecoration(
                color: AppColors.border,
                borderRadius: BorderRadius.circular(99),
              ),
            ),
          ),
          const SizedBox(height: 16),
          Text(
            'Give ${borrowersText(picked.length)} to',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 10),
          const Text(
            'With whom they are now',
            style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
          const SizedBox(height: 6),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final (who, n) in LateSection.holdersOf(picked))
                PanelChip.holder(
                  name: who?.name,
                  active: who?.active ?? true,
                  count: n,
                ),
            ],
          ),
          const SizedBox(height: 8),
          if (_error != null) ...[
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
            TextButton(onPressed: _load, child: const Text('Try again')),
          ] else if (employees == null)
            const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            )
          else if (employees.isEmpty)
            const Text('No employees yet. Add them in Home, Employee.')
          else
            for (final e in employees) _row(e),
        ],
      ),
    );
  }
}
