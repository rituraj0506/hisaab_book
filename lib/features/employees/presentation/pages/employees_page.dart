import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../reports/presentation/pages/employee_collections_view.dart';
import '../../data/models/employee_model.dart';
import '../cubits/employees_cubit.dart';
import '../widgets/employee_login_dialog.dart';
import '../widgets/popup_card.dart';
import 'assign_borrowers_page.dart';
import 'assign_by_late_page.dart';
import 'employee_form_page.dart';

enum _Action { borrowers, collections, edit, reset, turnOff, turnOn }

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
      case _Action.collections:
        await PersonCollectionsPage.open(context, who: e.id, name: e.name);
      case _Action.edit:
        await EmployeeFormPage.open(context, initial: e);
      case _Action.turnOn:
        await _try(context, () async {
          await cubit.setActive(e.id, active: true);
          return '${e.name} can log in again';
        });
      case _Action.turnOff:
        final ok = await PopupCard.confirm(
          context,
          icon: Icons.power_settings_new_rounded,
          color: AppColors.danger,
          title: 'Turn off login?',
          message: '${e.name} cannot use the app until you turn it on again.',
          action: 'Turn off',
          children: [
            PopupPoints([
              (Icons.logout_rounded, 'Logged out from their phone at once'),
              if (e.borrowers > 0)
                (
                  Icons.groups_rounded,
                  '${borrowersText(e.borrowers)} will still be with them; '
                      'give them to someone else',
                ),
            ]),
          ],
        );
        if (!ok || !context.mounted) return;
        await _try(context, () async {
          await cubit.setActive(e.id, active: false);
          return '${e.name} is logged out';
        });
      case _Action.reset:
        final ok = await PopupCard.confirm(
          context,
          icon: Icons.lock_reset_rounded,
          title: 'Reset password?',
          message: 'For ${e.name} · +91 ${e.mobile}',
          action: 'Reset',
          children: const [
            PopupPoints([
              (Icons.logout_rounded, 'Logged out; the old password stops'),
              (Icons.key_rounded, 'You get a new temporary password to share'),
              (
                Icons.lock_rounded,
                'They set their own password when they log in',
              ),
            ]),
          ],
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
                separatorBuilder: (_, _) => const SizedBox(height: 12),
                itemBuilder: (context, i) => i == 0
                    ? Column(
                        children: [
                          _Unassigned(count: state.unassigned),
                          const SizedBox(height: 10),
                          _ByLate(
                            onTap: () async {
                              await AssignByLatePage.open(context);
                              if (!cubit.isClosed) cubit.load();
                            },
                          ),
                        ],
                      )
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
    final done = count == 0;
    final color = done ? AppColors.success : AppColors.byaj;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: done ? AppColors.successSoft : AppColors.byajSoft,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Row(
        children: [
          Icon(
            done ? Icons.verified_rounded : Icons.person_search_rounded,
            color: color,
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Text(
              done
                  ? 'Every borrower has an employee.'
                  : '${borrowersText(count)} not assigned. '
                        'Open an employee to assign.',
              style: TextStyle(
                fontSize: 13.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// Opens the late borrowers by days late.
class _ByLate extends StatelessWidget {
  const _ByLate({required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(16),
      side: const BorderSide(color: AppColors.primaryBorder),
    ),
    clipBehavior: Clip.antiAlias,
    child: ListTile(
      onTap: onTap,
      leading: const Icon(Icons.schedule_rounded, color: AppColors.primary),
      title: const Text(
        'Assign by days late',
        style: TextStyle(fontWeight: FontWeight.w700),
      ),
      subtitle: const Text('31–60 days to one, 61–90 to another'),
      trailing: const Icon(Icons.chevron_right_rounded),
    ),
  );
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
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.circle, size: 7, color: color),
          const SizedBox(width: 6),
          Flexible(
            child: Text(
              text,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w700,
                color: color,
              ),
            ),
          ),
        ],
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
    Widget fact(IconData icon, String text) => Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 16, color: AppColors.textMuted),
        const SizedBox(width: 6),
        Flexible(
          child: Text(
            text,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
        ),
      ],
    );
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x0F0F172A),
            blurRadius: 16,
            offset: Offset(0, 5),
          ),
        ],
      ),
      child: Material(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 16, 10, 14),
                child: Row(
                  children: [
                    EmployeeAvatar(name: e.name, active: e.active),
                    const SizedBox(width: 14),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            e.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 16.5,
                              fontWeight: FontWeight.w800,
                              letterSpacing: -0.2,
                            ),
                          ),
                          if (e.designation != null)
                            Text(
                              e.designation!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: const TextStyle(
                                fontSize: 13,
                                color: AppColors.textMuted,
                              ),
                            ),
                          const SizedBox(height: 7),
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
              Container(
                color: const Color(0xFFF8F9FC),
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 11,
                ),
                child: Wrap(
                  spacing: 20,
                  runSpacing: 6,
                  children: [
                    fact(Icons.phone_iphone_rounded, '+91 ${e.mobile}'),
                    fact(Icons.groups_rounded, borrowersText(e.borrowers)),
                  ],
                ),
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
    final canUse = EmployeePermission.values
        .where(e.permissions.contains)
        .map((p) => p.label)
        .join(', ');
    final lines = [
      (Icons.phone_iphone_rounded, 'Mobile (login)', '+91 ${e.mobile}'),
      if (e.address != null)
        (Icons.location_on_outlined, 'Address', e.address!),
      if (e.joinedOn != null)
        (Icons.calendar_month_outlined, 'Joined', AppTheme.date(e.joinedOn!)),
      (
        Icons.login_rounded,
        'Last login',
        e.lastLoginAt == null ? 'Never' : AppTheme.dateTime(e.lastLoginAt!),
      ),
      (Icons.tune_rounded, 'Can use', canUse.isEmpty ? 'My borrowers' : canUse),
    ];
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
          Row(
            children: [
              EmployeeAvatar(name: e.name, size: 62, active: e.active),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      e.name,
                      style: const TextStyle(
                        fontSize: 20,
                        fontWeight: FontWeight.w800,
                        letterSpacing: -0.3,
                      ),
                    ),
                    if (e.designation != null)
                      Text(
                        e.designation!,
                        style: const TextStyle(color: AppColors.textMuted),
                      ),
                    const SizedBox(height: 7),
                    _StatusChip(employee: e),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            decoration: BoxDecoration(
              color: const Color(0xFFF8F9FC),
              borderRadius: BorderRadius.circular(18),
              border: Border.all(color: const Color(0xFFE6E8F0)),
            ),
            child: Column(
              children: [
                for (final (icon, label, value) in lines)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 7),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Icon(icon, size: 18, color: AppColors.textMuted),
                        const SizedBox(width: 10),
                        Text(
                          label,
                          style: const TextStyle(
                            fontSize: 13.5,
                            color: AppColors.textMuted,
                          ),
                        ),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Text(
                            value,
                            textAlign: TextAlign.right,
                            style: const TextStyle(
                              fontSize: 13.5,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (e.active || e.borrowers > 0)
            FilledButton.icon(
              onPressed: () => Navigator.pop(context, _Action.borrowers),
              icon: const Icon(Icons.groups_rounded),
              label: Text(
                e.active
                    ? 'Assign borrowers (${e.borrowers})'
                    : 'Their borrowers (${e.borrowers})',
              ),
            ),
          const SizedBox(height: 6),
          const _ActionRow(
            icon: Icons.payments_rounded,
            color: AppColors.success,
            title: 'Collections',
            hint: 'What they collected, with every payment',
            action: _Action.collections,
          ),
          const _ActionRow(
            icon: Icons.edit_rounded,
            color: Color(0xFF0284C7),
            title: 'Edit details',
            hint: 'Name, mobile, and what they can use',
            action: _Action.edit,
          ),
          if (e.active) ...const [
            _ActionRow(
              icon: Icons.lock_reset_rounded,
              color: AppColors.byaj,
              title: 'Reset password',
              hint: 'Makes a new temporary password',
              action: _Action.reset,
            ),
            _ActionRow(
              icon: Icons.power_settings_new_rounded,
              color: AppColors.danger,
              title: 'Turn off login',
              hint: 'Logs them out until you turn it on',
              action: _Action.turnOff,
            ),
          ] else
            const _ActionRow(
              icon: Icons.check_circle_rounded,
              color: AppColors.success,
              title: 'Turn on login',
              hint: 'They can use the app again',
              action: _Action.turnOn,
            ),
        ],
      ),
    );
  }
}

/// One thing to do in the employee's sheet, which closes with [action].
class _ActionRow extends StatelessWidget {
  const _ActionRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.hint,
    required this.action,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String hint;
  final _Action action;

  @override
  Widget build(BuildContext context) => InkWell(
    borderRadius: BorderRadius.circular(14),
    onTap: () => Navigator.pop(context, action),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 9),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(13),
            ),
            child: Icon(icon, size: 22, color: color),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                    color: action == _Action.turnOff ? color : null,
                  ),
                ),
                Text(
                  hint,
                  style: const TextStyle(
                    fontSize: 12.5,
                    color: AppColors.textMuted,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded, color: AppColors.textMuted),
        ],
      ),
    ),
  );
}
