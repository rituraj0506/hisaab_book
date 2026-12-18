import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../auth/presentation/cubits/auth_cubit.dart';
import '../../../borrowers/presentation/pages/borrowers_page.dart';
import '../../../borrowers/presentation/cubits/borrowers_cubit.dart';
import '../../../loans/presentation/cubits/loans_list_cubit.dart';
import '../cubits/dashboard_cubit.dart';
import '../../../loans/presentation/pages/create_loan_page.dart';
import '../../../loans/presentation/pages/loans_page.dart';
import '../../../reports/presentation/cubits/par_cubit.dart';
import '../../../reports/presentation/cubits/reports_cubit.dart';
import '../../../reports/presentation/pages/reports_page.dart';
import 'dashboard_page.dart';

/// Shell with a dark rounded bottom bar: Home, Borrowers, New loan (centre),
/// Loans, Reports. Logout is in the Account sheet on Home.
class HomePage extends StatefulWidget {
  const HomePage({super.key});

  /// Back in the app after this long (or on another day): the open tab loads
  /// fresh numbers by itself (owner, 18 Dec 2026). A quick look at another
  /// app (a call) loads nothing.
  static const staleAfter = Duration(minutes: 5);

  /// The time now; tests set their own.
  @visibleForTesting
  static DateTime Function() clock = DateTime.now;

  @override
  State<HomePage> createState() => _HomePageState();
}

class _HomePageState extends State<HomePage> {
  int _index = 0;
  late final AppLifecycleListener _lifecycle;

  /// When the app went to the background; null while it is in front.
  DateTime? _leftAt;

  @override
  void initState() {
    super.initState();
    _lifecycle = AppLifecycleListener(onHide: _left, onShow: _back);
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  void _left() => _leftAt ??= HomePage.clock();

  /// Back from the background: fresh numbers for the open tab if it was away
  /// long enough or the day changed ("today", late EMIs). The old numbers stay
  /// on screen while the new ones load.
  void _back() {
    final left = _leftAt;
    _leftAt = null;
    if (left == null || !mounted) return;
    final now = HomePage.clock();
    final newDay =
        now.year != left.year || now.month != left.month || now.day != left.day;
    if (newDay || now.difference(left) >= HomePage.staleAfter) _refresh(_index);
  }

  /// Loads tab [i] again.
  void _refresh(int i) {
    switch (i) {
      // Home: numbers change on other tabs (payments, new loans).
      case 0:
        context.read<DashboardCubit>().load();
      // Borrowers: loans and payments made elsewhere change their numbers.
      case 1:
        context.read<BorrowersCubit>().refresh();
      // Loans: same — payments elsewhere, kishte turning late (BUG-11).
      case 2:
        context.read<LoansListCubit>().refresh();
      case 3:
        context.read<ReportsCubit>().load();
        final par = context.read<ParCubit>();
        if (par.state.report != null) par.load(); // only once it has been opened
    }
  }

  void _select(int i) {
    if (i != _index) _refresh(i);
    setState(() => _index = i);
  }

  @override
  Widget build(BuildContext context) {
    return BlocListener<AuthCubit, AuthState>(
      listenWhen: (a, b) => b.status == AuthStatus.unauthenticated,
      listener: (context, _) =>
          Navigator.of(context)
              .pushNamedAndRemoveUntil(AppRoutes.login, (_) => false),
      // Back on Borrowers / Loans / Reports goes to the Home tab first;
      // Back on the Home tab leaves the app (Android's usual way).
      child: PopScope(
        canPop: _index == 0,
        onPopInvokedWithResult: (didPop, _) {
          if (!didPop && _index != 0) _select(0);
        },
        child: Scaffold(
          extendBody: true,
          body: IndexedStack(
            index: _index,
            children: [
              DashboardPage(onSwitchTab: _select),
              const BorrowersPage(),
              const LoansPage(),
              const ReportsPage(),
            ],
          ),
          bottomNavigationBar: _BottomBar(
            index: _index,
            onSelect: _select,
            onNewLoan: () async {
              final loans = context.read<LoansListCubit>();
              final dashboard = context.read<DashboardCubit>();
              final saved = await CreateLoanPage.open(context);
              if (saved == null) return;
              loans.added(saved);
              dashboard.load();
            },
          ),
        ),
      ),
    );
  }
}

class _BottomBar extends StatelessWidget {
  const _BottomBar({
    required this.index,
    required this.onSelect,
    required this.onNewLoan,
  });

  final int index;
  final ValueChanged<int> onSelect;
  final VoidCallback onNewLoan;

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      minimum: const EdgeInsets.fromLTRB(16, 0, 16, 12),
      child: Container(
        height: 70,
        padding: const EdgeInsets.symmetric(horizontal: 8),
        decoration: BoxDecoration(
          color: AppColors.navy,
          borderRadius: BorderRadius.circular(24),
          boxShadow: const [
            BoxShadow(
              color: Color(0x401E1B4B),
              blurRadius: 24,
              offset: Offset(0, 8),
            ),
          ],
        ),
        child: Row(
          children: [
            _NavItem(
              icon: Icons.home_rounded,
              label: 'Home',
              selected: index == 0,
              onTap: () => onSelect(0),
            ),
            _NavItem(
              icon: Icons.groups_rounded,
              label: 'Borrowers',
              selected: index == 1,
              onTap: () => onSelect(1),
            ),
            Expanded(
              child: Center(
                child: Tooltip(
                  message: 'New loan',
                  child: Material(
                    color: AppColors.primary,
                    borderRadius: BorderRadius.circular(18),
                    child: InkWell(
                      borderRadius: BorderRadius.circular(18),
                      onTap: onNewLoan,
                      child: const SizedBox(
                        width: 52,
                        height: 52,
                        child: Icon(
                          Icons.add_rounded,
                          color: Colors.white,
                          size: 28,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
            _NavItem(
              icon: Icons.account_balance_wallet_rounded,
              label: 'Loans',
              selected: index == 2,
              onTap: () => onSelect(2),
            ),
            _NavItem(
              icon: Icons.insights_rounded,
              label: 'Reports',
              selected: index == 3,
              onTap: () => onSelect(3),
            ),
          ],
        ),
      ),
    );
  }
}

class _NavItem extends StatelessWidget {
  const _NavItem({
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : const Color(0xFF9CA3D8);
    return Expanded(
      child: Semantics(
        selected: selected,
        button: true,
        label: label,
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: onTap,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              AnimatedContainer(
                duration: const Duration(milliseconds: 200),
                padding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 4,
                ),
                decoration: BoxDecoration(
                  color: selected
                      ? Colors.white.withValues(alpha: 0.14)
                      : Colors.transparent,
                  borderRadius: BorderRadius.circular(999),
                ),
                child: Icon(icon, color: color, size: 22),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 11,
                  fontWeight: selected ? FontWeight.w700 : FontWeight.w600,
                  color: color,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
