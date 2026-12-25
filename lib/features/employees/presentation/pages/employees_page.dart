import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../data/models/employee_model.dart';
import '../cubits/employees_cubit.dart';
import '../widgets/employee_login_dialog.dart';
import 'assign_borrowers_page.dart';
import 'employee_form_page.dart';

enum _Action { borrowers, edit, reset, turnOff, turnOn }

/// "1 borrower", "50 borrowers".
String borrowersText(int n) => '$n ${n == 1 ? 'borrower' : 'borrowers'}';

/// The lender's employees: add, edit, share a login, turn a login off.
class EmployeesPage extends StatelessWidget {
  const EmployeesPage({super.key});

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).pushNamed(AppRoutes.employees);

  Future<void> _add(BuildContext context) async {
    final login = await EmployeeFormPage.open(context);
    if (login != null && context.mounted) {
      await EmployeeLoginDialog.show(context, login);
    }
  }

  Future<void> _open(BuildContext context, EmployeeModel e) async {
    final action = await showModalBottomSheet<_Action>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => _EmployeeSheet(employee: e),
    );
    if (action == null || !context.mounted) return;
    final cubit = context.read<EmployeesCubit>();
    switch (action) {
      case _Action.borrowers:
        await AssignBorrowersPage.open(context, e);
        if (!cubit.isClosed) cubit.load();
      case _Action.edit:
        await EmployeeFormPage.open(context, initial: e);
      case _Action.turnOn:
        await _try(context, () async {
          await cubit.setActive(e.id, active: true);
          return '${e.name} can log in again';
        });
      case _Action.turnOff:
        final ok = await _confirm(
          context,
          title: 'Turn off login?',
          text:
              '${e.name} will be logged out at once and cannot log in until '
              'you turn it on again.'
              '${e.borrowers == 0 ? '' : ' ${borrowersText(e.borrowers)} '
                        'will still be with them; give them to someone else.'}',
          button: 'Turn off',
        );
        if (!ok || !context.mounted) return;
        await _try(context, () async {
          await cubit.setActive(e.id, active: false);
          return '${e.name} is logged out';
        });
      case _Action.reset:
        final ok = await _confirm(
          context,
          title: 'Reset password?',
          text:
              '${e.name} will be logged out, and you get a new temporary '
              'password to share.',
          button: 'Reset',
        );
        if (!ok || !context.mounted) return;
        EmployeeLogin? login;
        await _try(context, () async {
          login = await cubit.resetPassword(e.id);
          return null;
        });
        if (login != null && context.mounted) {
          await EmployeeLoginDialog.show(context, login!);
        }
    }
  }

  Future<bool> _confirm(
    BuildContext context, {
    required String title,
    required String text,
    required String button,
  }) async =>
      await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: Text(text),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.danger,
                minimumSize: const Size(0, 40),
              ),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(button),
            ),
          ],
        ),
      ) ??
      false;

  /// Runs [change]; shows its message, or the error.
  Future<void> _try(
    BuildContext context,
    Future<String?> Function() change,
  ) async {
    final messenger = ScaffoldMessenger.of(context);
    String? text;
    var color = AppColors.success;
    try {
      text = await change();
    } catch (e) {
      text = e.toString();
      color = AppColors.danger;
    }
    if (text == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(text), backgroundColor: color));
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(title: const Text('Employees')),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => _add(context),
        icon: const Icon(Icons.person_add_alt_1_rounded),
        label: const Text('Add employee'),
      ),
      body: BlocBuilder<EmployeesCubit, EmployeesState>(
        builder: (context, state) {
          final cubit = context.read<EmployeesCubit>();
          return switch (state.status) {
            EmployeesStatus.loading => const BorrowersSkeleton(),
            EmployeesStatus.failure => BorrowersErrorState(
              message: state.errorMessage,
              onRetry: cubit.load,
            ),
            EmployeesStatus.success when state.items.isEmpty =>
              BorrowerStateView(
                icon: Icons.badge_outlined,
                tint: AppColors.primary,
                title: 'No employees yet',
                message:
                    'Add the people who collect for you. Each one gets their '
                    'own login.',
                onRefresh: cubit.load,
              ),
            EmployeesStatus.success => RefreshIndicator(
              onRefresh: cubit.load,
              child: ListView.separated(
                // Room for the button below the last one.
                padding: const EdgeInsets.fromLTRB(20, 16, 20, 100),
                itemCount: state.items.length + 1,
                separatorBuilder: (_, _) => const SizedBox(height: 10),
                itemBuilder: (context, i) => i == 0
                    ? _Unassigned(count: state.unassigned)
                    : _EmployeeTile(
                        employee: state.items[i - 1],
                        onTap: () => _open(context, state.items[i - 1]),
                      ),
              ),
            ),
          };
        },
      ),
    );
  }
}

/// How many borrowers have no employee, above the list.
class _Unassigned extends StatelessWidget {
  const _Unassigned({required this.count});

  final int count;

  @override
  Widget build(BuildContext context) {
    return Text(
      count == 0
          ? 'Every borrower has an employee.'
          : '${borrowersText(count)} not assigned. Open an employee to assign.',
      style: TextStyle(
        fontSize: 13,
        fontWeight: FontWeight.w600,
        color: count == 0 ? AppColors.textMuted : AppColors.byaj,
      ),
    );
  }
}

/// "Login off", "First login pending" or "Active".
class _StatusChip extends StatelessWidget {
  const _StatusChip({required this.employee});

  final EmployeeModel employee;

  @override
  Widget build(BuildContext context) {
    final (text, color, back) = !employee.active
        ? ('Login off', AppColors.danger, AppColors.dangerSoft)
        : employee.mustChangePassword
        ? ('First login pending', AppColors.byaj, AppColors.byajSoft)
        : ('Active', AppColors.success, AppColors.successSoft);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
      decoration: BoxDecoration(
        color: back,
        borderRadius: BorderRadius.circular(99),
      ),
      child: Text(
        text,
        style: TextStyle(
          fontSize: 11.5,
          fontWeight: FontWeight.w700,
          color: color,
        ),
      ),
    );
  }
}

class _EmployeeTile extends StatelessWidget {
  const _EmployeeTile({required this.employee, required this.onTap});

  final EmployeeModel employee;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final e = employee;
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: const BorderSide(color: Color(0xFFEDEFF5)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              CircleAvatar(
                radius: 22,
                backgroundColor: AppColors.primarySoft,
                child: Text(
                  AppTheme.initials(e.name),
                  style: const TextStyle(
                    fontWeight: FontWeight.w700,
                    color: AppColors.primary,
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                    Text(
                      [
                        ?e.designation,
                        '+91 ${e.mobile}',
                        borrowersText(e.borrowers),
                      ].join('\n'),
                      style: const TextStyle(
                        fontSize: 12.5,
                        color: AppColors.textMuted,
                      ),
                    ),
                    const SizedBox(height: 6),
                    _StatusChip(employee: e),
                  ],
                ),
              ),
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

class _EmployeeSheet extends StatelessWidget {
  const _EmployeeSheet({required this.employee});

  final EmployeeModel employee;

  @override
  Widget build(BuildContext context) {
    final e = employee;
    final lines = [
      ('Mobile (login)', '+91 ${e.mobile}'),
      if (e.designation != null) ('Designation', e.designation!),
      if (e.address != null) ('Address', e.address!),
      if (e.joinedOn != null) ('Joined', AppTheme.date(e.joinedOn!)),
      (
        'Last login',
        e.lastLoginAt == null ? 'Never' : AppTheme.dateTime(e.lastLoginAt!),
      ),
    ];
    Widget button(String text, IconData icon, _Action action, {Color? color}) =>
        Padding(
          padding: const EdgeInsets.only(top: 10),
          child: OutlinedButton.icon(
            onPressed: () => Navigator.pop(context, action),
            style: color == null
                ? null
                : OutlinedButton.styleFrom(foregroundColor: color),
            icon: Icon(icon),
            label: Text(text),
          ),
        );
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 20),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            e.name,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 6),
          Align(
            alignment: Alignment.centerLeft,
            child: _StatusChip(employee: e),
          ),
          const SizedBox(height: 12),
          for (final (label, value) in lines)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  SizedBox(
                    width: 120,
                    child: Text(
                      label,
                      style: const TextStyle(color: AppColors.textMuted),
                    ),
                  ),
                  Expanded(
                    child: Text(
                      value,
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ),
                ],
              ),
            ),
          const SizedBox(height: 8),
          if (e.active || e.borrowers > 0)
            button(
              e.active
                  ? 'Assign borrowers (${e.borrowers})'
                  : 'Their borrowers (${e.borrowers})',
              Icons.groups_rounded,
              _Action.borrowers,
            ),
          button('Edit details', Icons.edit_rounded, _Action.edit),
          if (e.active) ...[
            button('Reset password', Icons.lock_reset_rounded, _Action.reset),
            button(
              'Turn off login',
              Icons.block_rounded,
              _Action.turnOff,
              color: AppColors.danger,
            ),
          ] else
            button('Turn on login', Icons.check_circle_outline, _Action.turnOn),
        ],
      ),
    );
  }
}
