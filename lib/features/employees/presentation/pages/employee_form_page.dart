import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/widgets/auth_validators.dart';
import '../../data/models/employee_model.dart';
import '../cubits/employees_cubit.dart';

/// Add an employee, or edit [initial]. Returns the login to share for a new
/// employee, null otherwise.
class EmployeeFormPage extends StatefulWidget {
  const EmployeeFormPage({super.key, this.initial});

  final EmployeeModel? initial;

  static Future<EmployeeLogin?> open(
    BuildContext context, {
    EmployeeModel? initial,
  }) => Navigator.of(context).push(
    MaterialPageRoute<EmployeeLogin>(
      builder: (_) => BlocProvider.value(
        value: context.read<EmployeesCubit>(),
        child: EmployeeFormPage(initial: initial),
      ),
    ),
  );

  @override
  State<EmployeeFormPage> createState() => _EmployeeFormPageState();
}

class _EmployeeFormPageState extends State<EmployeeFormPage> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.initial?.name);
  late final _mobile = TextEditingController(text: widget.initial?.mobile);
  late final _designation = TextEditingController(
    text: widget.initial?.designation,
  );
  late final _address = TextEditingController(text: widget.initial?.address);
  late DateTime? _joinedOn = _editing
      ? widget.initial!.joinedOn
      : DateUtils.dateOnly(DateTime.now());
  late final Set<EmployeePermission> _permissions = {
    ...widget.initial?.permissions ?? EmployeePermission.starting,
  };
  bool _saving = false;
  String? _error;

  bool get _editing => widget.initial != null;

  @override
  void dispose() {
    _name.dispose();
    _mobile.dispose();
    _designation.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _pickDate() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _joinedOn ?? now,
      firstDate: DateTime(1980),
      lastDate: DateTime(now.year + 1, 12, 31),
    );
    if (picked != null && mounted) setState(() => _joinedOn = picked);
  }

  Future<void> _save() async {
    if (_saving || !_form.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _error = null;
    });
    final cubit = context.read<EmployeesCubit>();
    final data = EmployeeFormData(
      name: _name.text,
      mobile: _mobile.text,
      designation: _designation.text,
      address: _address.text,
      joinedOn: _joinedOn,
      permissions: _permissions,
    );
    try {
      EmployeeLogin? login;
      if (_editing) {
        await cubit.update(widget.initial!.id, data);
      } else {
        login = await cubit.add(data);
      }
      if (mounted) Navigator.pop(context, login);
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
    const gap = SizedBox(height: 14);
    return Scaffold(
      appBar: AppBar(title: Text(_editing ? 'Edit employee' : 'Add employee')),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  key: const Key('employee-name'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  decoration: const InputDecoration(labelText: 'Full name *'),
                  validator: (v) => (v ?? '').trim().isEmpty
                      ? 'Enter the name'
                      : AuthValidators.name(v),
                ),
                gap,
                TextFormField(
                  key: const Key('employee-mobile'),
                  controller: _mobile,
                  keyboardType: TextInputType.phone,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(10),
                  ],
                  decoration: const InputDecoration(
                    labelText: 'Mobile number *',
                    prefixText: '+91  ',
                    helperText: 'The employee logs in with this number',
                  ),
                  validator: AuthValidators.mobile,
                ),
                gap,
                TextFormField(
                  key: const Key('employee-designation'),
                  controller: _designation,
                  textCapitalization: TextCapitalization.words,
                  textInputAction: TextInputAction.next,
                  inputFormatters: [LengthLimitingTextInputFormatter(60)],
                  decoration: const InputDecoration(
                    labelText: 'Designation',
                    hintText: 'e.g. Collection agent',
                  ),
                ),
                gap,
                TextFormField(
                  key: const Key('employee-address'),
                  controller: _address,
                  textCapitalization: TextCapitalization.words,
                  minLines: 1,
                  maxLines: 3,
                  inputFormatters: [LengthLimitingTextInputFormatter(300)],
                  decoration: const InputDecoration(labelText: 'Address'),
                ),
                gap,
                InkWell(
                  onTap: _pickDate,
                  child: InputDecorator(
                    isEmpty: _joinedOn == null,
                    decoration: InputDecoration(
                      labelText: 'Joining date',
                      suffixIcon: _joinedOn == null
                          ? const Icon(Icons.calendar_today_rounded, size: 20)
                          : IconButton(
                              tooltip: 'Clear joining date',
                              icon: const Icon(Icons.close_rounded, size: 20),
                              onPressed: () => setState(() => _joinedOn = null),
                            ),
                    ),
                    child: _joinedOn == null
                        ? null
                        : Text(AppTheme.date(_joinedOn!)),
                  ),
                ),
                const SizedBox(height: 20),
                const Text(
                  'What they can use',
                  style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
                ),
                const Text(
                  'Only for the borrowers you assign to them. Interest, '
                  'principal and profit are never shown.',
                  style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
                ),
                for (final p in EmployeePermission.values)
                  SwitchListTile(
                    key: Key('permission-${p.name}'),
                    contentPadding: EdgeInsets.zero,
                    title: Text(p.label),
                    subtitle: Text(p.hint),
                    value: _permissions.contains(p),
                    onChanged: (on) => setState(
                      () => on ? _permissions.add(p) : _permissions.remove(p),
                    ),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 14),
                    child: Text(
                      _error!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                const SizedBox(height: 22),
                FilledButton(
                  onPressed: _saving ? null : _save,
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(
                            strokeWidth: 2.5,
                            color: Colors.white,
                          ),
                        )
                      : Text(_editing ? 'Save changes' : 'Add and make login'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
