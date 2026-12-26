import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../borrowers/data/models/borrower_model.dart';
import '../../../borrowers/domain/borrowers_repository.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../data/models/employee_model.dart';
import '../../domain/employees_repository.dart';
import '../widgets/popup_card.dart';
import 'employees_page.dart' show borrowersText;

enum _Show { unassigned, theirs, all }

/// Give many borrowers to [employee] at once: filter or search, tick them (one
/// by one, the first N, or all shown) and assign. their own list takes them back.
class AssignBorrowersPage extends StatefulWidget {
  const AssignBorrowersPage({super.key, required this.employee});

  final EmployeeModel employee;

  static Future<void> open(BuildContext context, EmployeeModel employee) =>
      Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AssignBorrowersPage(employee: employee),
        ),
      );

  @override
  State<AssignBorrowersPage> createState() => _AssignBorrowersPageState();
}

class _AssignBorrowersPageState extends State<AssignBorrowersPage> {
  final _search = TextEditingController();

  /// Null while loading.
  List<BorrowerModel>? _all;
  String? _error;
  late _Show _show = _e.active ? _Show.unassigned : _Show.theirs;
  final _picked = <String>{};
  bool _saving = false;

  EmployeeModel get _e => widget.employee;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final all = await context.read<BorrowersRepository>().getBorrowers();
      if (!mounted) return;
      setState(() {
        _all = all
          ..sort(
            (a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()),
          );
        _error = null;
        _picked.removeWhere((id) => !all.any((b) => b.id == id));
      });
    } catch (e) {
      if (mounted) setState(() => _error = e.toString());
    }
  }

  bool _in(_Show show, BorrowerModel b) => switch (show) {
    _Show.unassigned => b.collector == null,
    _Show.theirs => b.collector?.id == _e.id,
    // Theirs are left out: there is nothing to assign.
    _Show.all => b.collector?.id != _e.id,
  };

  List<BorrowerModel> get _visible => [
    for (final b in _all ?? const <BorrowerModel>[])
      if (_in(_show, b) && b.matches(_search.text)) b,
  ];

  void _change(_Show show) => setState(() {
    _show = show;
    _picked.clear();
  });

  /// Ticks the first N of the list, e.g. 50 of 200.
  Future<void> _pickFirst(List<BorrowerModel> list) async {
    final n = await showDialog<int>(
      context: context,
      builder: (_) => _HowManyDialog(max: list.length, name: _e.name),
    );
    if (n == null || !mounted) return;
    setState(
      () => _picked
        ..clear()
        ..addAll(list.take(n).map((b) => b.id)),
    );
  }

  Future<void> _save() async {
    final taking = _show == _Show.theirs;
    final picked = _all!.where((b) => _picked.contains(b.id)).toList();
    final moving = taking ? 0 : picked.where((b) => b.collector != null).length;
    final messenger = ScaffoldMessenger.of(context);
    final repository = context.read<EmployeesRepository>();
    if (moving > 0 || taking) {
      final ok = await PopupCard.confirm(
        context,
        icon: taking ? Icons.undo_rounded : Icons.swap_horiz_rounded,
        title: taking
            ? 'Take back ${borrowersText(picked.length)}?'
            : 'Move from other employees?',
        message: taking
            ? '${_e.name} will no longer see them.'
            : 'With another employee now: $moving of ${picked.length}. '
                  'They will move to ${_e.name}, and the other employee '
                  'will no longer see them.',
        action: taking ? 'Take back' : 'Move',
      );
      if (!ok || !mounted) return;
    }
    setState(() => _saving = true);
    String text;
    var color = AppColors.success;
    try {
      await repository.assignBorrowers([
        for (final b in picked) b.id,
      ], employeeId: taking ? null : _e.id);
      _picked.clear();
      text = taking
          ? '${borrowersText(picked.length)} taken back'
          : '${borrowersText(picked.length)} assigned to ${_e.name}';
    } catch (e) {
      text = e.toString();
      color = AppColors.danger;
    }
    if (!mounted) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), backgroundColor: color));
    await _load(); // after an error too: part of them may be saved
    if (mounted) setState(() => _saving = false);
  }

  @override
  Widget build(BuildContext context) {
    final all = _all;
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: Text('Borrowers for ${_e.name}')),
      body: all == null
          ? _error == null
                ? const BorrowersSkeleton()
                : BorrowersErrorState(message: _error, onRetry: _load)
          : _list(all),
      bottomNavigationBar: all == null ? null : _bar(),
    );
  }

  Widget _list(List<BorrowerModel> all) {
    final list = _visible;
    final everyone =
        list.isNotEmpty && list.every((b) => _picked.contains(b.id));
    int count(_Show s) => all.where((b) => _in(s, b)).length;
    Widget chip(_Show s, String label) => Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text('$label (${count(s)})'),
        selected: _show == s,
        onSelected: _saving ? null : (_) => _change(s),
      ),
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: TextField(
            controller: _search,
            // What is ticked stays ticked while searching for more.
            onChanged: (_) => setState(() {}),
            textInputAction: TextInputAction.search,
            decoration: const InputDecoration(
              hintText: 'Search by name, mobile or village',
              prefixIcon: Icon(Icons.search_rounded),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          // Wrap: a long name must not push a chip off the screen.
          child: Wrap(
            children: [
              if (_e.active) chip(_Show.unassigned, 'Not assigned'),
              chip(_Show.theirs, 'With ${_e.name}'),
              if (_e.active) chip(_Show.all, 'All others'),
            ],
          ),
        ),
        if (list.isNotEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Wrap(
              children: [
                TextButton(
                  onPressed: _saving
                      ? null
                      : () => setState(() {
                          final ids = list.map((b) => b.id);
                          everyone
                              ? _picked.removeAll(ids.toList())
                              : _picked.addAll(ids);
                        }),
                  child: Text(
                    everyone ? 'Clear all' : 'Select all (${list.length})',
                  ),
                ),
                TextButton(
                  onPressed: _saving ? null : () => _pickFirst(list),
                  child: const Text('Select first…'),
                ),
              ],
            ),
          ),
        Expanded(
          child: list.isEmpty
              ? const Center(
                  child: Text(
                    'No borrowers here',
                    style: TextStyle(color: AppColors.textMuted),
                  ),
                )
              : ListView.builder(
                  itemCount: list.length,
                  itemBuilder: (context, i) {
                    final b = list[i];
                    final c = b.collector;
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
                            if (b.village.isNotEmpty) b.village,
                            '+91 ${b.mobile}',
                            if (c != null && c.id != _e.id) 'With ${c.name}',
                          ].join(' · '),
                        ),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _bar() => SafeArea(
    minimum: const EdgeInsets.all(16),
    child: FilledButton(
      onPressed: _picked.isEmpty || _saving ? null : _save,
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
              _picked.isEmpty
                  ? 'Select borrowers'
                  : _show == _Show.theirs
                  ? 'Take back ${borrowersText(_picked.length)}'
                  : 'Assign ${borrowersText(_picked.length)}',
            ),
    ),
  );
}

class _HowManyDialog extends StatefulWidget {
  const _HowManyDialog({required this.max, required this.name});

  final int max;
  final String name;

  @override
  State<_HowManyDialog> createState() => _HowManyDialogState();
}

class _HowManyDialogState extends State<_HowManyDialog> {
  final _text = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _done() {
    final n = int.tryParse(_text.text) ?? 0;
    if (n < 1 || n > widget.max) {
      setState(() => _error = 'Enter 1 to ${widget.max}');
    } else {
      Navigator.pop(context, n);
    }
  }

  void _set(int n) => setState(() {
    _error = null;
    _text.text = '$n';
  });

  @override
  Widget build(BuildContext context) {
    final max = widget.max;
    final now = int.tryParse(_text.text) ?? 0;
    Widget step(IconData icon, String tip, int to) => IconButton.filledTonal(
      tooltip: tip,
      onPressed: to < 1 || to > max ? null : () => _set(to),
      icon: Icon(icon),
    );
    return PopupCard(
      icon: Icons.checklist_rounded,
      title: 'Select how many?',
      message:
          'For ${widget.name}, from the top of the list of '
          '${borrowersText(max)}',
      action: 'Select',
      onAction: _done,
      children: [
        Row(
          children: [
            step(Icons.remove_rounded, 'One less', now - 1),
            const SizedBox(width: 10),
            Expanded(
              child: TextField(
                key: const Key('how-many'),
                controller: _text,
                autofocus: true,
                textAlign: TextAlign.center,
                keyboardType: TextInputType.number,
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(5),
                ],
                onChanged: (_) => setState(() => _error = null),
                onSubmitted: (_) => _done(),
                style: const TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.w800,
                  color: AppColors.primary,
                ),
                decoration: const InputDecoration(
                  hintText: '0',
                  fillColor: AppColors.primarySoft,
                  contentPadding: EdgeInsets.symmetric(vertical: 12),
                ),
              ),
            ),
            const SizedBox(width: 10),
            step(Icons.add_rounded, 'One more', now + 1),
          ],
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(
              _error!,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.danger,
                fontWeight: FontWeight.w600,
              ),
            ),
          ),
        const SizedBox(height: 14),
        Wrap(
          alignment: WrapAlignment.center,
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final n in [10, 25, 50, 100].where((n) => n < max))
              ChoiceChip(
                label: Text('$n'),
                showCheckmark: false,
                selected: now == n,
                onSelected: (_) => _set(n),
              ),
            ChoiceChip(
              label: Text('All $max'),
              showCheckmark: false,
              selected: now == max,
              onSelected: (_) => _set(max),
            ),
          ],
        ),
      ],
    );
  }
}
