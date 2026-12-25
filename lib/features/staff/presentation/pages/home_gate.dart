import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../auth/presentation/cubits/auth_cubit.dart';
import '../../../auth/presentation/widgets/change_password_sheet.dart';
import '../../../dashboard/presentation/widgets/account_sheet.dart';
import 'staff_home_page.dart';

/// The page at "/home": an employee gets their own home (after setting their own
/// password), everyone else gets [lender]. Nothing of the lender's home is built
/// for an employee, so none of its requests are sent.
class HomeGate extends StatelessWidget {
  const HomeGate({super.key, required this.lender});

  final WidgetBuilder lender;

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<AuthCubit, AuthState>(
      // Logging out clears the user: keep the page until login is shown.
      buildWhen: (a, b) =>
          b.user != null &&
          (a.user?.isEmployee != b.user!.isEmployee ||
              a.user?.mustChangePassword != b.user!.mustChangePassword),
      builder: (context, state) {
        final user = state.user;
        if (user == null || !user.isEmployee) return lender(context);
        return BlocListener<AuthCubit, AuthState>(
          listenWhen: (a, b) => b.status == AuthStatus.unauthenticated,
          listener: (context, _) =>
              Navigator.of(context)
                  .pushNamedAndRemoveUntil(AppRoutes.login, (_) => false),
          child: user.mustChangePassword
              ? const _SetPasswordPage()
              : const StaffHomePage(),
        );
      },
    );
  }
}

/// First login with the temporary password from the lender.
class _SetPasswordPage extends StatelessWidget {
  const _SetPasswordPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.white,
      appBar: AppBar(
        title: const Text('Welcome'),
        actions: [
          TextButton(
            onPressed: () => AccountSheet.confirmLogout(context),
            child: const Text('Logout'),
          ),
        ],
      ),
      body: const SafeArea(child: ChangePasswordSheet(firstLogin: true)),
    );
  }
}
