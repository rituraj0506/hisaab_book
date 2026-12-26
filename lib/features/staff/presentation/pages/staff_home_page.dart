import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../auth/data/models/user_model.dart';
import '../../../auth/presentation/cubits/auth_cubit.dart';
import '../../../borrowers/data/models/borrower_model.dart';
import '../../../borrowers/presentation/cubits/borrower_form_cubit.dart';
import '../../../borrowers/presentation/pages/borrower_form_page.dart';
import '../../../dashboard/presentation/widgets/account_sheet.dart';
import '../../../dashboard/presentation/widgets/feature_grid.dart';
import '../../../employees/data/models/employee_model.dart'
    show EmployeePermission;
import '../../../employees/presentation/widgets/popup_card.dart'
    show EmployeeAvatar;
import '../../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../../reports/presentation/pages/report_pdf_page.dart';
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

  /// The lender's own form; here it only adds. Shows the saved borrower.
  Future<void> _addBorrower() async {
    final staff = context.read<StaffRepository>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).push(
      MaterialPageRoute<BorrowerFormResult>(
        builder: (_) => BlocProvider(
          create: (_) =>
              BorrowerFormCubit.addOnly((data, {confirmNew = false}) async {
                final b = await staff.addBorrower(data, confirmNew: confirmNew);
                return BorrowerModel(
                  id: b.id,
                  name: b.name,
                  mobile: b.mobile,
                  address: b.address,
                );
              }),
          child: const BorrowerFormPage(),
        ),
      ),
    );
    if (result == null) return;
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('${result.borrower.name} added to My borrowers'),
          backgroundColor: AppColors.success,
        ),
      );
  }

  /// The lender's own page, with the employee's reports.
  Future<void> _openReports() {
    final user = context.read<AuthCubit>().state.user;
    final staff = context.read<StaffRepository>();
    return Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => ReportPdfPage.staff(
          lender: user?.name ?? 'AK Finance',
          lenderMobile: user?.mobile,
          staffStatement: staff.statement,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final user = context.select<AuthCubit, UserModel?>((c) => c.state.user);
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: AppColors.background,
        body: Column(
          children: [
            _Header(user: user),
            Expanded(child: _body(context)),
          ],
        ),
      ),
    );
  }

  Widget _body(BuildContext context) => StaffLoader<StaffHome>(
    key: _loader,
    load: context.read<StaffRepository>().getHome,
    builder: (context, home) => ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(16, 18, 16, 32),
      children: [
        if (home.borrowers == 0) ...[
          const _Empty(),
          const SizedBox(height: 14),
        ] else if (home.dueToday != null && home.late != null) ...[
          _ToCollect(
            dueToday: home.dueToday!,
            late: home.late!,
            waiting: home.waiting.amount,
          ),
          const SizedBox(height: 14),
        ],
        if (home.collectedToday != null || home.waiting.count > 0) ...[
          Row(
            children: [
              if (home.collectedToday != null)
                _Total(
                  'Collected today',
                  home.collectedToday!,
                  Icons.check_circle_rounded,
                  AppColors.success,
                ),
              if (home.collectedToday != null && home.waiting.count > 0)
                const SizedBox(width: 12),
              if (home.waiting.count > 0)
                _Total(
                  'To be approved',
                  home.waiting,
                  Icons.hourglass_top_rounded,
                  AppColors.byaj,
                ),
            ],
          ),
          const SizedBox(height: 14),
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
                onTap: () =>
                    _open(StaffBorrowersPage.open(context, StaffView.today)),
              ),
            if (home.can(EmployeePermission.overdue))
              FeatureItem(
                label: 'Overdue',
                icon: Icons.warning_amber_rounded,
                color: const Color(0xFFDC2626),
                badge: home.late?.count,
                onTap: () =>
                    _open(StaffBorrowersPage.open(context, StaffView.overdue)),
              ),
            FeatureItem(
              label: 'My collections',
              icon: Icons.receipt_long_rounded,
              color: const Color(0xFF7C3AED),
              badge: home.waiting.count,
              onTap: () => _open(MyCollectionsPage.open(context)),
            ),
            if (home.can(EmployeePermission.addBorrower))
              FeatureItem(
                label: 'Add borrower',
                icon: Icons.person_add_alt_1_rounded,
                color: const Color(0xFF7C3AED),
                onTap: () => _open(_addBorrower()),
              ),
            if (home.can(EmployeePermission.downloadReports))
              FeatureItem(
                label: 'Download reports',
                icon: Icons.download_rounded,
                color: const Color(0xFF4F46E5),
                onTap: () => _open(_openReports()),
              ),
          ],
        ),
      ],
    ),
  );
}

/// Navy top: who is logged in, and the account button.
class _Header extends StatelessWidget {
  const _Header({required this.user});

  final UserModel? user;

  @override
  Widget build(BuildContext context) {
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? 'Good morning'
        : hour < 17
        ? 'Good afternoon'
        : 'Good evening';
    final name = user?.name ?? '';
    return Container(
      padding: EdgeInsets.fromLTRB(
        20,
        MediaQuery.paddingOf(context).top + 14,
        12,
        22,
      ),
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [AppColors.navy, AppColors.primaryDark],
        ),
        borderRadius: BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      child: Row(
        children: [
          EmployeeAvatar(name: name),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  greeting,
                  style: const TextStyle(
                    fontSize: 13,
                    color: AppColors.onNavyMuted,
                  ),
                ),
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 20,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                    letterSpacing: -0.3,
                  ),
                ),
                if (user?.designation != null)
                  Text(
                    user!.designation!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12.5,
                      color: AppColors.onNavyMuted,
                    ),
                  ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'Account',
            onPressed: () => AccountSheet.show(context),
            icon: const Icon(Icons.settings_rounded, color: Colors.white),
          ),
        ],
      ),
    );
  }
}

const _shadow = [
  BoxShadow(color: Color(0x120F172A), blurRadius: 20, offset: Offset(0, 6)),
];

/// Today's work: late and due today together, then each of them.
class _ToCollect extends StatelessWidget {
  const _ToCollect({
    required this.dueToday,
    required this.late,
    required this.waiting,
  });

  final StaffTotal dueToday;
  final StaffTotal late;

  /// Collected but not approved; not taken off the two above.
  final double waiting;

  Widget _part(String label, StaffTotal t, Color color, Color back) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: back,
        borderRadius: BorderRadius.circular(16),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: FontWeight.w700,
              color: color,
            ),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              inr(t.amount),
              style: TextStyle(
                fontSize: 19,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          Text(
            '${t.count} borrower${t.count == 1 ? '' : 's'}',
            style: const TextStyle(
              fontSize: 12,
              color: AppColors.textSecondary,
            ),
          ),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final amount = dueToday.amount + late.amount;
    return Container(
      padding: const EdgeInsets.all(18),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(22),
        boxShadow: _shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            amount > 0 ? 'To collect now' : 'Nothing to collect now',
            style: const TextStyle(
              fontSize: 13.5,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          if (amount > 0)
            FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                inr(amount),
                style: const TextStyle(
                  fontSize: 32,
                  fontWeight: FontWeight.w800,
                  color: AppColors.navy,
                  letterSpacing: -0.6,
                ),
              ),
            ),
          if (amount > 0 && waiting > 0)
            Text(
              'Your ${inr(waiting)} waiting for approval is not taken off yet',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.byaj,
              ),
            ),
          const SizedBox(height: 14),
          Row(
            children: [
              _part(
                'Due today',
                dueToday,
                AppColors.success,
                AppColors.successSoft,
              ),
              const SizedBox(width: 10),
              _part('Late', late, AppColors.danger, AppColors.dangerSoft),
            ],
          ),
        ],
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty();

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(24),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(22),
      boxShadow: _shadow,
    ),
    child: const Column(
      children: [
        Icon(Icons.groups_rounded, size: 44, color: AppColors.primary),
        SizedBox(height: 10),
        Text(
          'No borrowers assigned yet. Borrowers your lender gives you '
          'will appear here.',
          textAlign: TextAlign.center,
          style: TextStyle(height: 1.4, color: AppColors.textSecondary),
        ),
      ],
    ),
  );
}

class _Total extends StatelessWidget {
  const _Total(this.label, this.total, this.icon, this.color);

  final String label;
  final StaffTotal total;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) => Expanded(
    child: Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        boxShadow: _shadow,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, size: 18, color: color),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 12.5,
                    fontWeight: FontWeight.w600,
                    color: AppColors.textSecondary,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              inr(total.amount),
              style: TextStyle(
                fontSize: 20,
                fontWeight: FontWeight.w800,
                color: color,
              ),
            ),
          ),
          Text(
            '${total.count} receipt${total.count == 1 ? '' : 's'}',
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
    ),
  );
}
