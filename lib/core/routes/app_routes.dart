import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../features/auth/presentation/pages/login_page.dart';
import '../../features/auth/presentation/pages/register_page.dart';
import '../../features/borrowers/data/models/borrower_model.dart';
import '../../features/borrowers/domain/borrowers_repository.dart';
import '../../features/borrowers/presentation/cubits/borrower_form_cubit.dart';
import '../../features/borrowers/presentation/cubits/borrower_profile_cubit.dart';
import '../../features/borrowers/presentation/cubits/borrowers_cubit.dart';
import '../../features/borrowers/presentation/cubits/deleted_borrowers_cubit.dart';
import '../../features/borrowers/presentation/pages/borrower_form_page.dart';
import '../../features/borrowers/presentation/pages/borrower_profile_page.dart';
import '../../features/borrowers/presentation/pages/deleted_borrowers_page.dart';
import '../../features/collections/data/models/collection_models.dart';
import '../../features/collections/domain/collections_repository.dart';
import '../../features/collections/presentation/cubits/dues_cubit.dart';
import '../../features/collections/data/models/dues_models.dart';
import '../../features/collections/presentation/pages/collections_page.dart';
import '../../features/dashboard/domain/dashboard_repository.dart';
import '../../features/dashboard/presentation/cubits/dashboard_cubit.dart';
import '../../features/dashboard/presentation/pages/home_page.dart';
import '../../features/employees/domain/employees_repository.dart';
import '../../features/employees/presentation/cubits/employees_cubit.dart';
import '../../features/employees/presentation/pages/employees_page.dart';
import '../../features/staff/presentation/pages/home_gate.dart';
import '../../features/loans/domain/loans_repository.dart';
import '../../features/loans/data/models/loan_preview.dart';
import '../../features/loans/presentation/cubits/create_loan_cubit.dart';
import '../../features/loans/presentation/cubits/loan_details_cubit.dart';
import '../../features/loans/presentation/cubits/loans_list_cubit.dart';
import '../../features/loans/presentation/pages/create_loan_page.dart';
import '../../features/loans/presentation/pages/loan_details_page.dart';
import '../../features/reports/domain/reports_repository.dart';
import '../../features/reports/presentation/cubits/par_cubit.dart';
import '../../features/reports/presentation/cubits/reports_cubit.dart';
import '../../features/reports/presentation/pages/report_pdf_page.dart';
import '../../features/reports/presentation/pages/graphs_page.dart';
import '../../features/reports/data/models/statement_models.dart';
import '../../features/auth/presentation/cubits/auth_cubit.dart';

/// Route names and the page (with its cubits) each one opens.
class AppRoutes {
  AppRoutes._();

  static const login = '/login';
  static const register = '/register';
  static const home = '/home';
  static const addBorrower = '/borrowers/add';
  static const editBorrower = '/borrowers/edit';
  static const borrowerProfile = '/borrowers/profile';
  static const deletedBorrowers = '/borrowers/deleted';
  static const createLoan = '/loans/create';
  static const loanDetails = '/loans/details';
  static const collections = '/collections';
  static const reportPdf = '/reports/pdf';
  static const graphs = '/reports/graphs';
  static const employees = '/employees';

  /// The app starts with just this one page (see MaterialApp.onGenerateInitialRoutes).
  static List<Route<dynamic>> initialRoutes(String name) => [
    onGenerateRoute(RouteSettings(name: name)),
  ];

  static Route<dynamic> onGenerateRoute(RouteSettings settings) {
    final args = settings.arguments;
    final Widget page = switch (settings.name) {
      login => const LoginPage(),
      register => const RegisterPage(),
      // An employee gets their own home there (HomeGate).
      home => HomeGate(
        lender: (_) => MultiBlocProvider(
          providers: [
            BlocProvider(
              create: (c) =>
                  DashboardCubit(c.read<DashboardRepository>())..load(),
            ),
            BlocProvider(
              create: (c) =>
                  BorrowersCubit(c.read<BorrowersRepository>())..load(),
            ),
            BlocProvider(
              create: (c) => LoansListCubit(c.read<LoansRepository>())..load(),
            ),
            BlocProvider(
              create: (c) => ReportsCubit(c.read<ReportsRepository>())..load(),
            ),
            BlocProvider(create: (c) => ParCubit(c.read<ReportsRepository>())),
          ],
          child: const HomePage(),
        ),
      ),
      addBorrower => BlocProvider(
        create: (c) => BorrowerFormCubit(c.read<BorrowersRepository>()),
        child: const BorrowerFormPage(),
      ),
      editBorrower => BlocProvider(
        create: (c) => BorrowerFormCubit(c.read<BorrowersRepository>()),
        child: BorrowerFormPage(initial: args! as BorrowerModel),
      ),
      borrowerProfile => BlocProvider(
        create: (c) => BorrowerProfileCubit(
          c.read<BorrowersRepository>(),
          args! as BorrowerModel,
        )..load(),
        child: const BorrowerProfilePage(),
      ),
      deletedBorrowers => BlocProvider(
        create: (c) =>
            DeletedBorrowersCubit(c.read<BorrowersRepository>())..load(),
        child: const DeletedBorrowersPage(),
      ),
      createLoan => BlocProvider(
        create: (c) => CreateLoanCubit(
          c.read<LoansRepository>(),
          // A saved loan = correct it (owner, 18 Dec 2026); else a new loan.
          borrower: args is BorrowerModel ? args : null,
          correcting: args is LoanPreview ? args : null,
        )..init(),
        child: const CreateLoanPage(),
      ),
      loanDetails => BlocProvider(
        create: (c) =>
            LoanDetailsCubit(c.read<LoansRepository>(), args! as LoanPreview)
              ..load(),
        child: const LoanDetailsPage(),
      ),
      // Home tiles: Collect Payment → today; Overdue → every late EMI.
      collections => BlocProvider(
        create: (c) => DuesCubit(
          c.read<CollectionsRepository>(),
          mode: args == CollectionView.overdue
              ? DuesMode.overdue
              : DuesMode.collect,
        )..load(),
        child: const CollectionsPage(),
      ),
      reportPdf => Builder(
        builder: (context) => ReportPdfPage(
          lender:
              context.read<AuthCubit>().state.user?.displayName ?? 'AK Finance',
          lenderMobile: context.read<AuthCubit>().state.user?.mobile,
          initialType: args as ReportType? ?? ReportType.collection,
        ),
      ),
      graphs => const GraphsPage(),
      employees => BlocProvider(
        create: (c) => EmployeesCubit(c.read<EmployeesRepository>())..load(),
        child: const EmployeesPage(),
      ),
      _ => const _UnknownPage(),
    };
    return MaterialPageRoute(builder: (_) => page, settings: settings);
  }
}

/// A page name the app does not know: never a dead end, always a way home.
class _UnknownPage extends StatelessWidget {
  const _UnknownPage();

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text(
                'This page is not available.',
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed: () => Navigator.of(context).pushNamedAndRemoveUntil(
                  context.read<AuthCubit>().state.status ==
                          AuthStatus.authenticated
                      ? AppRoutes.home
                      : AppRoutes.login,
                  (_) => false,
                ),
                child: const Text('Go to Home'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
