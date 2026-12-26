import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../data/models/employee_model.dart';
import '../../data/models/late_borrower_model.dart';
import '../../domain/employees_repository.dart';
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
      appBar: AppBar(title: const Text('Assign by days late')),
      body: sections == null
          ? _error == null
                ? const BorrowersSkeleton()
                : BorrowersErrorState(message: _error, onRetry: _load)
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                children: [
                  const Text(
                    'Choose a section and give it to an employee. The '
                    'borrowers stay with that employee until you change it, '
                    'also when their days late change.',
                    style: TextStyle(color: AppColors.textSecondary),
                  ),
                  const SizedBox(height: 14),
                  if (sections.every((s) => s.borrowers.isEmpty))
                    const Padding(
                      padding: EdgeInsets.all(32),
                      child: Text(
                        'Nobody is late',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppColors.textMuted),
                      ),
                    )
                  else
                    for (final s in sections) ...[
                      _SectionCard(
                        section: s,
                        onTap: s.borrowers.isEmpty ? null : () => _open(s),
                      ),
                      const SizedBox(height: 10),
                    ],
                ],
              ),
            ),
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
    final empty = s.borrowers.isEmpty;
    const muted = TextStyle(fontSize: 13, color: AppColors.textMuted);
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: const BorderSide(color: Color(0xFFEDEFF5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: empty ? AppColors.surfaceMuted : AppColors.dangerSoft,
                  borderRadius: BorderRadius.circular(14),
                ),
                child: Icon(
                  Icons.schedule_rounded,
                  color: empty ? AppColors.textMuted : AppColors.danger,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      '${s.label} late',
                      style: const TextStyle(
                        fontSize: 15.5,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    if (empty)
                      const Text('Nobody', style: muted)
                    else ...[
                      Text(
                        '${borrowersText(s.borrowers.length)} · '
                        '${inr(s.lateAmount)} late',
                        style: const TextStyle(
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                          color: AppColors.textSecondary,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(s.who, style: muted),
                    ],
                  ],
                ),
              ),
              if (!empty)
                const Icon(
                  Icons.chevron_right_rounded,
                  color: AppColors.textMuted,
                ),
            ],
          ),
        ),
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
    final e = await showModalBottomSheet<EmployeeModel>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) =>
          _PickEmployeeSheet(title: 'Give ${borrowersText(_picked.length)} to'),
    );
    if (e == null || !mounted) return;
    final picked = _all.where((b) => _picked.contains(b.id)).toList();
    final moving = picked
        .where((b) => b.collector != null && b.collector!.id != e.id)
        .length;
    if (moving > 0) {
      final ok = await PopupCard.confirm(
        context,
        icon: Icons.swap_horiz_rounded,
        title: 'Move from other employees?',
        message:
            'With another employee now: $moving of ${picked.length}. They '
            'will move to ${e.name}, and the other employee will no longer '
            'see them.',
        action: 'Move',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    try {
      await context.read<EmployeesRepository>().assignBorrowers([
        for (final b in picked) b.id,
      ], employeeId: e.id);
      if (mounted) {
        Navigator.pop(
          context,
          '${borrowersText(picked.length)} assigned to ${e.name}',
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
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        backgroundColor: AppColors.background,
        appBar: AppBar(title: Text('${widget.section.label} late')),
        body: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      '${_picked.length} of ${_all.length} selected',
                      style: const TextStyle(fontWeight: FontWeight.w700),
                    ),
                  ),
                  TextButton(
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
              child: ListView.builder(
                itemCount: _all.length,
                itemBuilder: (_, i) {
                  final b = _all[i];
                  return Material(
                    color: Colors.white,
                    child: CheckboxListTile(
                      value: _picked.contains(b.id),
                      onChanged: _saving
                          ? null
                          : (on) => setState(
                              () => on!
                                  ? _picked.add(b.id)
                                  : _picked.remove(b.id),
                            ),
                      controlAffinity: ListTileControlAffinity.leading,
                      title: Text(
                        b.name,
                        style: const TextStyle(fontWeight: FontWeight.w600),
                      ),
                      subtitle: Text(
                        [
                          '${_days(b.days)} late',
                          inr(b.lateAmount),
                          if (b.lateLoans > 1) '${b.lateLoans} late loans',
                          b.village ?? '+91 ${b.mobile}',
                          b.collector == null
                              ? 'Not assigned'
                              : 'With ${b.collector!.name}',
                        ].join(' · '),
                      ),
                    ),
                  );
                },
              ),
            ),
          ],
        ),
        bottomNavigationBar: SafeArea(
          minimum: const EdgeInsets.all(16),
          child: FilledButton(
            onPressed: _picked.isEmpty || _saving ? null : _assign,
            child: Text(
              _saving
                  ? 'Saving…'
                  : _picked.isEmpty
                  ? 'Select borrowers'
                  : 'Assign ${borrowersText(_picked.length)}',
            ),
          ),
        ),
      ),
    );
  }
}

/// The employees who can log in; closes with the chosen one.
class _PickEmployeeSheet extends StatefulWidget {
  const _PickEmployeeSheet({required this.title});

  final String title;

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

  @override
  Widget build(BuildContext context) {
    final employees = _employees;
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.title,
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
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
            for (final e in employees)
              ListTile(
                contentPadding: EdgeInsets.zero,
                leading: EmployeeAvatar(name: e.name, size: 42),
                title: Text(
                  e.name,
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                subtitle: Text(
                  [
                    ?e.designation,
                    'Has ${borrowersText(e.borrowers)}',
                  ].join(' · '),
                ),
                trailing: const Icon(Icons.chevron_right_rounded),
                onTap: () => Navigator.pop(context, e),
              ),
        ],
      ),
    );
  }
}
