import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/presentation/widgets/auth_validators.dart';
import '../../../borrowers/presentation/widgets/borrower_form_section.dart';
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

  /// What the form held when it opened.
  late final String _start;

  bool get _editing => widget.initial != null;

  bool get _dirty => jsonEncode(_data.toUpdateJson()) != _start;

  EmployeeFormData get _data => EmployeeFormData(
    name: _name.text,
    mobile: _mobile.text,
    designation: _designation.text,
    address: _address.text,
    joinedOn: _joinedOn,
    permissions: _permissions,
  );

  @override
  void initState() {
    super.initState();
    _start = jsonEncode(_data.toUpdateJson());
    // The card at the top follows what is typed.
    for (final c in [_name, _mobile, _designation, _address]) {
      c.addListener(() => setState(() {}));
    }
  }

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
    if (_saving) return;
    FocusScope.of(context).unfocus();
    if (!_form.currentState!.validate()) {
      setState(() => _error = 'Please fix the highlighted fields');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    final cubit = context.read<EmployeesCubit>();
    final data = _data;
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

  Future<void> _confirmDiscard() async {
    final navigator = Navigator.of(context);
    final discard = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(_editing ? 'Discard changes?' : 'Discard employee?'),
        content: const Text('What you entered will be lost.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Keep editing'),
          ),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: AppColors.danger,
              minimumSize: const Size(0, 40),
            ),
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Discard'),
          ),
        ],
      ),
    );
    if (discard ?? false) navigator.pop();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_dirty && !_saving,
    onPopInvokedWithResult: (didPop, _) {
      if (!didPop && !_saving) _confirmDiscard();
    },
    child: AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        // Not a lazy list: every field must be there to be checked on save.
        body: SingleChildScrollView(
          child: Form(
            key: _form,
            // What was wrong is being corrected.
            onChanged: () {
              if (_error != null) setState(() => _error = null);
            },
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _header(),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 24),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      _loginSection(),
                      const SizedBox(height: 14),
                      _jobSection(),
                      const SizedBox(height: 14),
                      _accessSection(),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        bottomNavigationBar: _saveBar(),
      ),
    ),
  );

  Widget _header() {
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        const Positioned.fill(
          bottom: 60,
          child: DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.navy, AppColors.primaryDark],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(8, top + 4, 16, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  IconButton(
                    tooltip: 'Back',
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(
                      Icons.arrow_back_rounded,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 4),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          _editing ? 'Edit employee' : 'Add employee',
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w800,
                            color: Colors.white,
                            letterSpacing: -0.3,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          _editing
                              ? 'Details, and what they can use'
                              : 'They get their own login for this app',
                          style: const TextStyle(
                            fontSize: 13,
                            color: AppColors.onNavyMuted,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              Padding(
                padding: const EdgeInsets.only(left: 8),
                child: _EmployeeCard(
                  name: _name.text.trim(),
                  mobile: _mobile.text,
                  designation: _designation.text.trim(),
                  features: _permissions.length,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _loginSection() => BorrowerFormSection(
    icon: Icons.person_rounded,
    color: AppColors.primary,
    title: 'Name and login',
    subtitle: 'The name is printed on their receipts',
    children: [
      BorrowerField(
        key: const Key('employee-name'),
        controller: _name,
        label: 'Full name',
        hint: 'e.g. Suresh Kumar',
        icon: Icons.badge_outlined,
        required: true,
        textCapitalization: TextCapitalization.words,
        validator: (v) => (v ?? '').trim().isEmpty
            ? 'Enter the name'
            : AuthValidators.name(v),
      ),
      BorrowerField(
        key: const Key('employee-mobile'),
        controller: _mobile,
        label: 'Mobile number',
        hint: '10-digit number',
        helper: 'They log in with this number',
        icon: Icons.phone_iphone_rounded,
        required: true,
        valid: AuthValidators.mobile(_mobile.text) == null,
        prefixText: '+91  ',
        keyboardType: TextInputType.phone,
        validator: AuthValidators.mobile,
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(10),
        ],
      ),
    ],
  );

  Widget _jobSection() => BorrowerFormSection(
    icon: Icons.work_rounded,
    color: const Color(0xFFEA580C),
    title: 'Job details',
    subtitle: 'Only you see the address and joining date',
    badge: 'Optional',
    children: [
      BorrowerField(
        key: const Key('employee-designation'),
        controller: _designation,
        label: 'Designation',
        hint: 'Type or choose below',
        icon: Icons.workspace_premium_outlined,
        textCapitalization: TextCapitalization.words,
        inputFormatters: [LengthLimitingTextInputFormatter(60)],
      ),
      Padding(
        padding: const EdgeInsets.only(bottom: 14),
        child: Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final d in const [
              'Collection agent',
              'Field officer',
              'Manager',
            ])
              ChoiceChip(
                label: Text(d),
                showCheckmark: false,
                visualDensity: VisualDensity.compact,
                selected: _designation.text.trim() == d,
                onSelected: (on) => _designation.text = on ? d : '',
              ),
          ],
        ),
      ),
      BorrowerField(
        key: const Key('employee-address'),
        controller: _address,
        label: 'Address',
        icon: Icons.location_on_outlined,
        textCapitalization: TextCapitalization.words,
        maxLines: 3,
        inputFormatters: [LengthLimitingTextInputFormatter(300)],
      ),
      _joiningDate(),
    ],
  );

  Widget _joiningDate() {
    final radius = BorderRadius.circular(14);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Material(
        color: const Color(0xFFF8F9FC),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: const BorderSide(color: Color(0xFFE6E8F0)),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: _pickDate,
          child: SizedBox(
            height: 58,
            child: Row(
              children: [
                const SizedBox(width: 14),
                const Icon(
                  Icons.calendar_month_outlined,
                  size: 20,
                  color: AppColors.textMuted,
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text(
                        'Joining date',
                        style: TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                      Text(
                        _joinedOn == null
                            ? 'Choose a date'
                            : AppTheme.date(_joinedOn!),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                if (_joinedOn != null)
                  IconButton(
                    tooltip: 'Clear joining date',
                    icon: const Icon(
                      Icons.close_rounded,
                      size: 20,
                      color: AppColors.textMuted,
                    ),
                    onPressed: () => setState(() => _joinedOn = null),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _accessSection() => BorrowerFormSection(
    icon: Icons.tune_rounded,
    color: AppColors.success,
    title: 'What they can use',
    subtitle: 'Only for the borrowers you assign to them',
    children: [
      for (final p in EmployeePermission.values)
        _PermissionTile(
          key: Key('permission-${p.name}'),
          permission: p,
          on: _permissions.contains(p),
          onChanged: (on) =>
              setState(() => on ? _permissions.add(p) : _permissions.remove(p)),
        ),
      Container(
        margin: const EdgeInsets.only(top: 2, bottom: 12),
        padding: const EdgeInsets.all(12),
        decoration: BoxDecoration(
          color: AppColors.successSoft,
          borderRadius: BorderRadius.circular(14),
        ),
        child: const Row(
          children: [
            Icon(Icons.shield_rounded, size: 20, color: AppColors.success),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'Interest, principal and profit are never shown to them.',
                style: TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w600,
                  color: AppColors.success,
                ),
              ),
            ),
          ],
        ),
      ),
    ],
  );

  /// Always in sight; an error is said right above the button.
  Widget _saveBar() => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      boxShadow: [
        BoxShadow(
          color: Color(0x140F172A),
          blurRadius: 18,
          offset: Offset(0, -4),
        ),
      ],
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        // Above the keyboard: a bottom bar is not moved by the Scaffold.
        padding: EdgeInsets.fromLTRB(
          16,
          12,
          16,
          12 + MediaQuery.viewInsetsOf(context).bottom,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Text(
                  _error!,
                  style: const TextStyle(
                    color: AppColors.danger,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            FilledButton(
              onPressed: _saving || (_editing && !_dirty) ? null : _save,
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
  );
}

/// The employee as typed so far.
class _EmployeeCard extends StatelessWidget {
  const _EmployeeCard({
    required this.name,
    required this.mobile,
    required this.designation,
    required this.features,
  });

  final String name;
  final String mobile;
  final String designation;
  final int features;

  @override
  Widget build(BuildContext context) {
    final named = name.isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: const [
          BoxShadow(
            color: Color(0x261E1B4B),
            blurRadius: 28,
            offset: Offset(0, 12),
          ),
        ],
      ),
      child: Row(
        children: [
          Container(
            width: 56,
            height: 56,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: named
                    ? const [Color(0xFF6366F1), AppColors.primary]
                    : const [Color(0xFFE2E8F0), Color(0xFFCBD5E1)],
              ),
            ),
            alignment: Alignment.center,
            child: named
                ? Text(
                    AppTheme.initials(name),
                    style: const TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                      color: Colors.white,
                    ),
                  )
                : const Icon(
                    Icons.person_rounded,
                    color: Colors.white,
                    size: 30,
                  ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  named ? name : 'Employee name',
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w800,
                    color: named ? AppColors.textPrimary : AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 3),
                Text(
                  [
                    mobile.isEmpty ? '+91 ·····' : '+91 $mobile',
                    if (designation.isNotEmpty) designation,
                  ].join('  ·  '),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 8),
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 3,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primarySoft,
                    borderRadius: BorderRadius.circular(99),
                  ),
                  child: Text(
                    '$features of ${EmployeePermission.values.length} features on',
                    style: const TextStyle(
                      fontSize: 11,
                      fontWeight: FontWeight.w700,
                      color: AppColors.primary,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// One feature with its switch; the whole row can be tapped.
class _PermissionTile extends StatelessWidget {
  const _PermissionTile({
    super.key,
    required this.permission,
    required this.on,
    required this.onChanged,
  });

  final EmployeePermission permission;
  final bool on;
  final ValueChanged<bool> onChanged;

  @override
  Widget build(BuildContext context) {
    // The same icons and colours as the tiles on the employee's home.
    final (icon, color) = switch (permission) {
      EmployeePermission.overview => (
        Icons.insights_rounded,
        const Color(0xFF0284C7),
      ),
      EmployeePermission.collectPayment => (
        Icons.payments_rounded,
        const Color(0xFF059669),
      ),
      EmployeePermission.overdue => (
        Icons.warning_amber_rounded,
        const Color(0xFFDC2626),
      ),
      EmployeePermission.addBorrower => (
        Icons.person_add_alt_1_rounded,
        const Color(0xFF7C3AED),
      ),
      EmployeePermission.downloadReports => (
        Icons.download_rounded,
        const Color(0xFF4F46E5),
      ),
    };
    final radius = BorderRadius.circular(14);
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Material(
        color: on ? color.withValues(alpha: 0.05) : const Color(0xFFF8F9FC),
        shape: RoundedRectangleBorder(
          borderRadius: radius,
          side: BorderSide(
            color: on ? color.withValues(alpha: 0.35) : const Color(0xFFE6E8F0),
          ),
        ),
        child: InkWell(
          borderRadius: radius,
          onTap: () => onChanged(!on),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 8, 10),
            child: Row(
              children: [
                Icon(icon, size: 24, color: on ? color : AppColors.textMuted),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        permission.label,
                        style: const TextStyle(
                          fontSize: 14.5,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        permission.hint,
                        style: const TextStyle(
                          fontSize: 12,
                          color: AppColors.textMuted,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                Switch(value: on, onChanged: onChanged),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
