import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/cubits/auth_cubit.dart';
import '../../../dashboard/presentation/widgets/account_sheet.dart';
import '../../../dashboard/presentation/widgets/feature_grid.dart';
import '../../../employees/data/models/employee_model.dart'
    show EmployeePermission;
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../data/models/staff_models.dart';
import '../../domain/staff_repository.dart';
import '../widgets/staff_loader.dart';
import 'my_collections_page.dart';
import 'staff_borrowers_page.dart';

/// The employee's home: totals of their own borrowers, and a tile for each feature
/// the lender has switched on.
class StaffHomePage extends StatefulWidget {
  const StaffHomePage({super.key});

  @override
  State<StaffHomePage> createState() => _StaffHomePageState();
}

class _StaffHomePageState extends State<StaffHomePage> {
  final _loader = GlobalKey<StaffLoaderState<StaffHome>>();
  late final AppLifecycleListener _lifecycle;

  @override
  void initState() {
    super.initState();
    // Back in the app: the lender may have assigned more, or it is a new day.
    _lifecycle = AppLifecycleListener(
      onShow: () => _loader.currentState?.reload(),
    );
  }

  @override
  void dispose() {
    _lifecycle.dispose();
    super.dispose();
  }

  Future<void> _open(Future<void> page) async {
    await page;
    await _loader.currentState?.reload();
  }

  @override
  Widget build(BuildContext context) {
    final user = context.select<AuthCubit, UserModel?>((c) => c.state.user);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(user?.name ?? '', overflow: TextOverflow.ellipsis),
            if (user?.designation != null)
              Text(
                user!.designation!,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  fontSize: 12.5,
                  fontWeight: FontWeight.w500,
                  color: AppColors.textMuted,
                ),
              ),
          ],
        ),
        actions: [
          IconButton(
            tooltip: 'Account',
            onPressed: () => AccountSheet.show(context),
            icon: const Icon(Icons.account_circle_outlined),
          ),
        ],
      ),
      body: StaffLoader<StaffHome>(
        key: _loader,
        load: context.read<StaffRepository>().getHome,
        builder: (context, home) => ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            if (home.borrowers == 0)
              const Padding(
                padding: EdgeInsets.only(bottom: 16),
                child: Text(
                  'No borrowers assigned yet. Borrowers your lender gives you '
                  'will appear here.',
                  style: TextStyle(color: AppColors.textSecondary),
                ),
              ),
            if (home.dueToday != null && home.late != null) ...[
              Row(
                children: [
                  _Total('Due today', home.dueToday!, AppColors.success),
                  const SizedBox(width: 12),
                  _Total('Late', home.late!, AppColors.danger),
                ],
              ),
              if (home.collectedToday != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    _Total(
                      'Collected today',
                      home.collectedToday!,
                      AppColors.textPrimary,
                      unit: 'receipt',
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 16),
            ],
            FeatureGrid(
              items: [
                FeatureItem(
                  label: 'My borrowers',
                  icon: Icons.groups_rounded,
                  color: const Color(0xFF0284C7),
                  badge: home.borrowers,
                  onTap: () =>
                      _open(StaffBorrowersPage.open(context, StaffView.all)),
                ),
                if (home.can(EmployeePermission.collectPayment))
                  FeatureItem(
                    label: 'Due today',
                    icon: Icons.payments_rounded,
                    color: const Color(0xFF059669),
                    badge: home.dueToday?.count,
                    onTap: () => _open(
                      StaffBorrowersPage.open(context, StaffView.today),
                    ),
                  ),
                if (home.can(EmployeePermission.overdue))
                  FeatureItem(
                    label: 'Overdue',
                    icon: Icons.warning_amber_rounded,
                    color: const Color(0xFFDC2626),
                    badge: home.late?.count,
                    onTap: () => _open(
                      StaffBorrowersPage.open(context, StaffView.overdue),
                    ),
                  ),
                FeatureItem(
                  label: 'My collections',
                  icon: Icons.receipt_long_rounded,
                  color: const Color(0xFF7C3AED),
                  badge: home.waiting.count,
                  onTap: () => _open(MyCollectionsPage.open(context)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.total, this.color, {this.unit = 'borrower'});

  final String label;
  final StaffTotal total;
  final Color color;
  final String unit;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: const TextStyle(color: AppColors.textSecondary)),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              inr(total.amount),
              style: TextStyle(
                fontSize: 22,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          Text(
            '${total.count} $unit${total.count == 1 ? '' : 's'}',
            style: const TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
        ],
      ),
    ),
  );
}
