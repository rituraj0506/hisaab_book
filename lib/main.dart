import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import 'core/network/dio_client.dart';
import 'core/network/secure_storage.dart';
import 'core/routes/app_routes.dart';
import 'core/theme/app_theme.dart';
import 'features/approvals/data/approvals_repository_impl.dart';
import 'features/approvals/domain/approvals_repository.dart';
import 'features/auth/data/auth_repository_impl.dart';
import 'features/auth/domain/auth_repository.dart';
import 'features/auth/presentation/cubits/auth_cubit.dart';
import 'features/borrowers/data/borrowers_repository_impl.dart';
import 'features/borrowers/domain/borrowers_repository.dart';
import 'features/collections/data/collections_repository_impl.dart';
import 'features/collections/domain/collections_repository.dart';
import 'features/dashboard/data/dashboard_repository_impl.dart';
import 'features/dashboard/domain/dashboard_repository.dart';
import 'features/employees/data/employees_repository_impl.dart';
import 'features/employees/domain/employees_repository.dart';
import 'features/loans/data/loans_repository_impl.dart';
import 'features/loans/domain/loans_repository.dart';
import 'features/payments/data/payments_repository_impl.dart';
import 'features/payments/domain/payments_repository.dart';
import 'features/reports/data/reports_repository_impl.dart';
import 'features/reports/domain/reports_repository.dart';
import 'features/staff/data/staff_repository_impl.dart';
import 'features/staff/domain/staff_repository.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final storage = SecureStorage();
  late final AuthCubit authCubit;
  final client = DioClient(
    storage: storage,
    onUnauthorized: () => authCubit.sessionExpired(),
  );
  final authRepository = AuthRepositoryImpl(client: client, storage: storage);
  authCubit = AuthCubit(authRepository);
  await authCubit.checkSession();

  runApp(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AuthRepository>.value(value: authRepository),
        RepositoryProvider<DashboardRepository>(
          create: (_) => DashboardRepositoryImpl(client),
        ),
        RepositoryProvider<BorrowersRepository>(
          create: (_) => BorrowersRepositoryImpl(client),
        ),
        RepositoryProvider<LoansRepository>(
          create: (_) => LoansRepositoryImpl(client),
        ),
        RepositoryProvider<PaymentsRepository>(
          create: (_) => PaymentsRepositoryImpl(client),
        ),
        RepositoryProvider<CollectionsRepository>(
          create: (_) => CollectionsRepositoryImpl(client),
        ),
        RepositoryProvider<ReportsRepository>(
          create: (_) => ReportsRepositoryImpl(client),
        ),
        RepositoryProvider<ApprovalsRepository>(
          create: (_) => ApprovalsRepositoryImpl(client),
        ),
        RepositoryProvider<StaffRepository>(
          create: (_) => StaffRepositoryImpl(client),
        ),
        RepositoryProvider<EmployeesRepository>(
          create: (_) => EmployeesRepositoryImpl(client),
        ),
      ],
      child: BlocProvider.value(
        value: authCubit,
        child: AkFinanceApp(
          loggedIn: authCubit.state.status == AuthStatus.authenticated,
        ),
      ),
    ),
  );
}

class AkFinanceApp extends StatelessWidget {
  const AkFinanceApp({super.key, required this.loggedIn});

  final bool loggedIn;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'AK Finance',
      debugShowCheckedModeBanner: false,

      theme: AppTheme.light,
      initialRoute: loggedIn ? AppRoutes.home : AppRoutes.login,
      // Only the first page itself. Without this Flutter also puts "/" under
      // "/home" (or "/login"), and Back on Home showed "Page not found".
      onGenerateInitialRoutes: AppRoutes.initialRoutes,
      onGenerateRoute: AppRoutes.onGenerateRoute,
    );
  }
}
