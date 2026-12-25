import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../borrowers/data/models/borrower_model.dart';
import '../../data/models/employee_model.dart';
import '../../domain/employees_repository.dart';

/// Choose who collects from one borrower (from the borrower's page).
class ChooseEmployeeSheet extends StatefulWidget {
  const ChooseEmployeeSheet({super.key, required this.borrower});

  final BorrowerModel borrower;

  /// True when it was changed.
  static Future<bool> show(
    BuildContext context,
    BorrowerModel borrower,
  ) async =>
      await showModalBottomSheet<bool>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => RepositoryProvider.value(
          value: context.read<EmployeesRepository>(),
          child: ChooseEmployeeSheet(borrower: borrower),
        ),
      ) ??
      false;

  @override
  State<ChooseEmployeeSheet> createState() => _ChooseEmployeeSheetState();
}

class _ChooseEmployeeSheetState extends State<ChooseEmployeeSheet> {
  /// Null while loading.
  List<EmployeeModel>? _employees;
  bool _saving = false;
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

  Future<void> _save(String? employeeId) async {
    if (_saving) return;
    if (employeeId == widget.borrower.collector?.id) {
      return Navigator.pop(context, false);
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await context.read<EmployeesRepository>().assignBorrowers([
        widget.borrower.id,
      ], employeeId: employeeId);
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = e.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final current = widget.borrower.collector?.id;
    final employees = _employees;
    Widget row(String title, String? subtitle, String? id) => ListTile(
      contentPadding: EdgeInsets.zero,
      enabled: !_saving,
      title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
      subtitle: subtitle == null ? null : Text(subtitle),
      trailing: id == current
          ? const Icon(Icons.check_rounded, color: AppColors.primary)
          : null,
      onTap: () => _save(id),
    );
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Who collects from ${widget.borrower.name}?',
            style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: AppColors.danger)),
          if (employees == null)
            _error == null
                ? const Padding(
                    padding: EdgeInsets.all(24),
                    child: Center(child: CircularProgressIndicator()),
                  )
                : TextButton(onPressed: _load, child: const Text('Try again'))
          else ...[
            if (employees.isEmpty)
              const Text('No employees yet. Add them in Home, Employees.'),
            for (final e in employees)
              row(e.name, e.designation ?? '+91 ${e.mobile}', e.id),
            if (current != null) row('Nobody', 'Take back from them', null),
          ],
        ],
      ),
    );
  }
}
