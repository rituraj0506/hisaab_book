import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/cubits/auth_cubit.dart';
import '../../../auth/presentation/widgets/change_password_sheet.dart';

/// What was tapped in the sheet.
enum AccountAction { changePassword, logout }

/// The lender's account: who is signed in, Change password and Logout.
class AccountSheet extends StatelessWidget {
  const AccountSheet({super.key});

  /// Opens the sheet; "Logout" there closes it and asks to confirm here
  /// (the sheet's own context is gone by then).
  static Future<void> show(BuildContext context) async {
    final action = await showModalBottomSheet<AccountAction>(
      context: context,
      backgroundColor: Colors.white,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (_) => BlocProvider.value(
        value: context.read<AuthCubit>(),
        child: const AccountSheet(),
      ),
    );
    if (!context.mounted) return;
    switch (action) {
      case AccountAction.logout:
        await confirmLogout(context);
      case AccountAction.changePassword:
        await ChangePasswordSheet.show(context);
      case null:
        break;
    }
  }

  /// Asks first, then logs out. HomePage sends the user to the login screen.
  static Future<void> confirmLogout(BuildContext context) async {
    final authCubit = context.read<AuthCubit>();
    final ok = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Logout?'),
        content: const Text('You will need to log in again to use AK Finance.'),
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
            child: const Text('Logout'),
          ),
        ],
      ),
    );
    if (ok == true) await authCubit.logout();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.select<AuthCubit, UserModel?>((c) => c.state.user);
    final name = user?.displayName ?? 'Lender';
    final mobile = user?.mobile;
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 12, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Center(
              child: Container(
                width: 40,
                height: 4,
                decoration: BoxDecoration(
                  color: const Color(0xFFD9DCE5),
                  borderRadius: BorderRadius.circular(99),
                ),
              ),
            ),
            const SizedBox(height: 18),
            Row(
              children: [
                CircleAvatar(
                  radius: 26,
                  backgroundColor: AppColors.primarySoft,
                  child: Text(
                    AppTheme.initials(name),
                    style: const TextStyle(
                      fontWeight: FontWeight.w800,
                      color: AppColors.primary,
                    ),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name,
                        style: const TextStyle(
                          fontSize: 17,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      if (mobile != null)
                        Text(
                          '+91 $mobile',
                          style: const TextStyle(color: AppColors.textMuted),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            OutlinedButton.icon(
              key: const Key('account-change-password'),
              onPressed: () => Navigator.pop(context, AccountAction.changePassword),
              icon: const Icon(Icons.lock_reset_rounded),
              label: const Text('Change password'),
            ),
            const SizedBox(height: 10),
            OutlinedButton.icon(
              onPressed: () => Navigator.pop(context, AccountAction.logout),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.danger,
                side: const BorderSide(color: Color(0xFFF3C7C7)),
              ),
              icon: const Icon(Icons.logout_rounded),
              label: const Text('Logout'),
            ),
          ],
        ),
      ),
    );
  }
}
