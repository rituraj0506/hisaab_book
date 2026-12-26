import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../documents/statement_sheet.dart';

import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../employees/presentation/widgets/choose_employee_sheet.dart';
import '../../../loans/presentation/pages/create_loan_page.dart';
import '../../../loans/presentation/widgets/borrower_loans_section.dart';
import '../../data/models/borrower_model.dart';
import '../../domain/borrowers_repository.dart';
import '../cubits/borrower_profile_cubit.dart';
import '../cubits/borrowers_cubit.dart';
import '../widgets/borrower_activity.dart';
import 'borrower_form_page.dart';

/// What happened on the profile, handed back to the Borrowers list.
sealed class BorrowerProfileResult {
  const BorrowerProfileResult();
}

class BorrowerProfileUpdated extends BorrowerProfileResult {
  const BorrowerProfileUpdated(this.borrower);
  final BorrowerModel borrower;
}

/// The server no longer has this borrower (removed on another phone).
class BorrowerProfileGone extends BorrowerProfileResult {
  const BorrowerProfileGone(this.borrower);
  final BorrowerModel borrower;
}

class BorrowerProfileRemoved extends BorrowerProfileResult {
  const BorrowerProfileRemoved(this.borrower, this.result);
  final BorrowerModel borrower;
  final BorrowerDeleteResult result;
}

/// One borrower: contact, KYC, address, activity history,
/// with Edit, Delete and Give loan.
class BorrowerProfilePage extends StatelessWidget {
  const BorrowerProfilePage({super.key});

  /// Opens the profile from the Borrowers list and applies what happened
  /// there (edit / delete) to the list. A hidden (archived) borrower can be
  /// brought back straight from the snackbar.
  static Future<void> open(BuildContext context, BorrowerModel borrower) async {
    final list = context.read<BorrowersCubit>();
    final repository = context.read<BorrowersRepository>();
    final messenger = ScaffoldMessenger.of(context);
    final result = await Navigator.of(context).pushNamed(
      AppRoutes.borrowerProfile,
      arguments: borrower,
    ) as BorrowerProfileResult?;

    switch (result) {
      case BorrowerProfileUpdated(:final borrower):
        list.replaced(borrower);
      case BorrowerProfileRemoved(:final borrower, :final result):
        list.removed(borrower.id);
        final archived = result == BorrowerDeleteResult.archived;
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text('${borrower.name} deleted'),
              action: archived
                  ? SnackBarAction(
                      label: 'UNDO',
                      onPressed: () async {
                        try {
                          list.added(
                            await repository.restoreBorrower(borrower.id),
                          );
                        } catch (e) {
                          messenger.showSnackBar(
                            SnackBar(content: Text(e.toString())),
                          );
                        }
                      },
                    )
                  : null,
            ),
          );
      case BorrowerProfileGone(:final borrower):
        list.removed(borrower.id);
        messenger
          ..hideCurrentSnackBar()
          ..showSnackBar(
            SnackBar(
              content: Text(
                '${borrower.name} is no longer in your list '
                '(removed on another phone).',
              ),
            ),
          );
      case null:
        break;
    }
  }

  @override
  Widget build(BuildContext context) {
    return BlocConsumer<BorrowerProfileCubit, BorrowerProfileState>(
      listenWhen: (a, b) =>
          a.deleteResult != b.deleteResult ||
          a.errorMessage != b.errorMessage ||
          a.gone != b.gone,
      listener: (context, state) {
        if (state.deleteResult != null) {
          Navigator.of(context)
              .pop(BorrowerProfileRemoved(state.borrower, state.deleteResult!));
        } else if (state.gone) {
          Navigator.of(context).pop(BorrowerProfileGone(state.borrower));
        } else if (state.errorMessage != null) {
          // Also when the first load fails: never pretend the old copy is fresh.
          final cubit = context.read<BorrowerProfileCubit>();
          ScaffoldMessenger.of(context)
            ..hideCurrentSnackBar()
            ..showSnackBar(
              SnackBar(
                content: Text(state.errorMessage!),
                backgroundColor: AppColors.danger,
                persist: false,
                duration: const Duration(seconds: 8),
                action: state.loaded
                    ? null
                    : SnackBarAction(
                        label: 'Try again',
                        textColor: Colors.white,
                        onPressed: cubit.load,
                      ),
              ),
            );
        }
      },
      builder: (context, state) {
        final b = state.borrower;
        return PopScope(
          canPop: false,
          onPopInvokedWithResult: (didPop, _) {
            if (!didPop) {
              Navigator.of(context).pop(BorrowerProfileUpdated(b));
            }
          },
          child: AnnotatedRegion<SystemUiOverlayStyle>(
            value: SystemUiOverlayStyle.light,
            child: Scaffold(
              backgroundColor: AppColors.background,
              body: Stack(
                children: [
                  RefreshIndicator(
                    onRefresh: context.read<BorrowerProfileCubit>().load,
                    edgeOffset: MediaQuery.paddingOf(context).top,
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        _Header(borrower: b),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              BorrowerLoansSection(
                                borrowerId: b.id,
                                // Reloads when the loan count changes (new loan given).
                                version: b.loanCount,
                              ),
                              const SizedBox(height: 14),
                              _CollectorCard(borrower: b),
                              const SizedBox(height: 14),
                              _ContactCard(borrower: b),
                              const SizedBox(height: 14),
                              _AddressCard(borrower: b),
                              const SizedBox(height: 14),
                              BorrowerActivity(
                                borrower: b,
                                loading: !state.loaded && state.loading,
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (state.deleting)
                    const ColoredBox(
                      color: Color(0x66FFFFFF),
                      child: Center(child: CircularProgressIndicator()),
                    ),
                ],
              ),
              bottomNavigationBar: _GiveLoanBar(borrower: b),
            ),
          ),
        );
      },
    );
  }
}

Future<void> _edit(BuildContext context) async {
  final cubit = context.read<BorrowerProfileCubit>();
  final updated = await BorrowerFormPage.openEdit(
    context,
    cubit.state.borrower,
  );
  if (updated != null) cubit.edited(updated);
}

Future<void> _delete(BuildContext context) async {
  final cubit = context.read<BorrowerProfileCubit>();
  final state = cubit.state;
  final b = state.borrower;

  if (b.hasActiveLoans) {
    final loans = b.loanCount == 1
        ? '1 active loan'
        : '${b.loanCount} active loans';
    await showDialog<void>(
      context: context,
      builder: (ctx) => AlertDialog(
        icon: const Icon(
          Icons.lock_clock_rounded,
          color: AppColors.byaj,
          size: 32,
        ),
        title: Text('Can\'t delete ${b.name.split(' ').first} yet'),
        content: Text(
          '${b.name} has $loans (${AppTheme.rupees(b.outstanding)} due). '
          'Settle them first, then you can delete.',
        ),
        actions: [
          FilledButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('OK'),
          ),
        ],
      ),
    );
    return;
  }

  // Never had a loan: erased. Had loans: hidden, history kept, restorable.
  final String message;
  if (!state.loaded) {
    message =
        'If they never had a loan they are removed for good. Otherwise '
        'they are hidden and their loan history stays in reports.';
  } else if (b.pastLoans == 0) {
    message = 'They have no loans, so they will be removed permanently.';
  } else {
    final loans = b.pastLoans == 1
        ? '1 old loan stays'
        : '${b.pastLoans} old loans stay';
    message =
        'They will be hidden from your list. Their $loans in reports, and '
        'you can restore them anytime from Deleted borrowers.';
  }

  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      title: Text('Delete ${b.name}?'),
      content: Text(message),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(ctx, false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: AppColors.danger),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (ok ?? false) await cubit.delete();
}

class _Header extends StatelessWidget {
  const _Header({required this.borrower});

  final BorrowerModel borrower;

  @override
  Widget build(BuildContext context) {
    final b = borrower;
    final top = MediaQuery.paddingOf(context).top;
    return Stack(
      children: [
        Positioned.fill(
          bottom: 46,
          child: const DecoratedBox(
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [AppColors.navy, Color(0xFF312E81)],
              ),
              borderRadius: BorderRadius.vertical(bottom: Radius.circular(30)),
            ),
          ),
        ),
        Padding(
          padding: EdgeInsets.fromLTRB(8, top + 4, 8, 0),
          child: Column(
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
                  const Spacer(),
                  IconButton(
                    tooltip: 'Share statement',
                    onPressed: () => StatementSheet.forBorrower(context, b.id),
                    icon: const Icon(
                      Icons.description_outlined,
                      color: Colors.white,
                    ),
                  ),
                  IconButton(
                    tooltip: 'Edit borrower',
                    onPressed: () => _edit(context),
                    icon: const Icon(Icons.edit_outlined, color: Colors.white),
                  ),
                  PopupMenuButton<String>(
                    tooltip: 'More',
                    icon: const Icon(
                      Icons.more_vert_rounded,
                      color: Colors.white,
                    ),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    onSelected: (_) => _delete(context),
                    itemBuilder: (_) => const [
                      PopupMenuItem(
                        value: 'delete',
                        child: Row(
                          children: [
                            Icon(
                              Icons.delete_outline_rounded,
                              color: AppColors.danger,
                              size: 20,
                            ),
                            SizedBox(width: 10),
                            Text(
                              'Delete borrower',
                              style: TextStyle(color: AppColors.danger),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0xFF818CF8), AppColors.primary],
                  ),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.25),
                    width: 3,
                  ),
                ),
                alignment: Alignment.center,
                child: Text(
                  AppTheme.initials(b.name),
                  style: const TextStyle(
                    fontSize: 26,
                    fontWeight: FontWeight.w800,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Text(
                  b.name,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    fontSize: 22,
                    fontWeight: FontWeight.w800,
                    letterSpacing: -0.3,
                    color: Colors.white,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                [
                  '+91 ${b.mobile}',
                  if (b.createdAt != null)
                    'Since ${AppTheme.monthYear(b.createdAt!)}',
                ].join('  ·  '),
                style: const TextStyle(
                  fontSize: 13,
                  color: AppColors.onNavyMuted,
                ),
              ),
              const SizedBox(height: 20),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                child: _StatsCard(borrower: b),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _StatsCard extends StatelessWidget {
  const _StatsCard({required this.borrower});

  final BorrowerModel borrower;

  @override
  Widget build(BuildContext context) {
    Widget stat(String label, String value, Color color) => Expanded(
      child: Column(
        children: [
          Text(
            value,
            style: TextStyle(
              fontSize: 20,
              fontWeight: FontWeight.w800,
              color: color,
              letterSpacing: -0.3,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            label,
            style: const TextStyle(fontSize: 12, color: AppColors.textMuted),
          ),
        ],
      ),
    );

    return Container(
      padding: const EdgeInsets.symmetric(vertical: 16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: const [
          BoxShadow(
            color: Color(0x1F1E1B4B),
            blurRadius: 24,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: IntrinsicHeight(
        child: Row(
          children: [
            stat(
              'Active loans',
              '${borrower.loanCount}',
              AppColors.textPrimary,
            ),
            const VerticalDivider(width: 1, indent: 4, endIndent: 4),
            stat(
              'Outstanding',
              AppTheme.rupees(borrower.outstanding),
              borrower.outstanding > 0 ? AppColors.byaj : AppColors.textPrimary,
            ),
          ],
        ),
      ),
    );
  }
}

/// White card with a small heading, used for each profile section.
class _Card extends StatelessWidget {
  const _Card({required this.title, required this.children, this.action});

  final String title;
  final List<Widget> children;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                    color: AppColors.textSecondary,
                    letterSpacing: 0.2,
                  ),
                ),
              ),
              ?action,
            ],
          ),
          const SizedBox(height: 6),
          ...children,
        ],
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.icon, required this.label, this.value});

  final IconData icon;
  final String label;

  /// null = not added yet (shown muted).
  final String? value;

  @override
  Widget build(BuildContext context) {
    final missing = value == null || value!.isEmpty;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 9),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: const Color(0xFFF4F5F9),
              borderRadius: BorderRadius.circular(11),
            ),
            child: Icon(icon, size: 18, color: AppColors.textSecondary),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  label,
                  style: const TextStyle(
                    fontSize: 12,
                    color: AppColors.textMuted,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  missing ? 'Not added' : value!,
                  style: TextStyle(
                    fontSize: 14.5,
                    fontWeight: missing ? FontWeight.w400 : FontWeight.w600,
                    color: missing
                        ? AppColors.textMuted
                        : AppColors.textPrimary,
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

/// Which employee collects from this borrower, with Assign / Change.
class _CollectorCard extends StatelessWidget {
  const _CollectorCard({required this.borrower});

  final BorrowerModel borrower;

  Future<void> _choose(BuildContext context) async {
    final profile = context.read<BorrowerProfileCubit>();
    final changed = await ChooseEmployeeSheet.show(context, borrower);
    if (changed && !profile.isClosed) profile.load();
  }

  @override
  Widget build(BuildContext context) {
    final c = borrower.collector;
    return _Card(
      title: 'COLLECTED BY',
      action: TextButton(
        onPressed: () => _choose(context),
        style: TextButton.styleFrom(
          visualDensity: VisualDensity.compact,
          padding: const EdgeInsets.symmetric(horizontal: 8),
        ),
        child: Text(c == null ? 'Assign' : 'Change'),
      ),
      children: [
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Text(
            c == null
                ? 'No employee assigned'
                : c.active
                ? c.name
                : '${c.name} (login off)',
            style: TextStyle(
              fontSize: 14.5,
              fontWeight: c == null ? FontWeight.w400 : FontWeight.w600,
              color: c == null
                  ? AppColors.textMuted
                  : c.active
                  ? AppColors.textPrimary
                  : AppColors.danger,
            ),
          ),
        ),
        if (borrower.addedBy != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Text(
              'Added by ${borrower.addedBy!.name}',
              style: const TextStyle(
                fontSize: 13,
                color: AppColors.textSecondary,
              ),
            ),
          ),
      ],
    );
  }
}

class _ContactCard extends StatelessWidget {
  const _ContactCard({required this.borrower});

  final BorrowerModel borrower;

  @override
  Widget build(BuildContext context) {
    final b = borrower;
    return _Card(
      title: 'CONTACT & KYC',
      children: [
        _InfoRow(
          icon: Icons.phone_iphone_rounded,
          label: 'Mobile',
          value: '+91 ${b.mobile}',
        ),
        _InfoRow(
          icon: Icons.fingerprint_rounded,
          label: 'Aadhaar',
          value: b.maskedAadhaar,
        ),
        _InfoRow(
          icon: Icons.credit_card_rounded,
          label: 'PAN',
          value: b.maskedPan,
        ),
      ],
    );
  }
}

class _AddressCard extends StatelessWidget {
  const _AddressCard({required this.borrower});

  final BorrowerModel borrower;

  @override
  Widget build(BuildContext context) {
    final a = borrower.address;
    String? join(List<String?> parts) {
      final s = parts.whereType<String>().where((p) => p.isNotEmpty).join(', ');
      return s.isEmpty ? null : s;
    }

    if (a.isEmpty) {
      return _Card(
        title: 'ADDRESS',
        action: TextButton(
          onPressed: () => _edit(context),
          style: TextButton.styleFrom(
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: const Text('Add'),
        ),
        children: const [
          Padding(
            padding: EdgeInsets.only(bottom: 10),
            child: Text(
              'No address added',
              style: TextStyle(fontSize: 14, color: AppColors.textMuted),
            ),
          ),
        ],
      );
    }

    return _Card(
      title: 'ADDRESS',
      children: [
        _InfoRow(
          icon: Icons.home_outlined,
          label: 'House / street',
          value: a.line,
        ),
        if (a.landmark != null)
          _InfoRow(
            icon: Icons.place_outlined,
            label: 'Landmark',
            value: a.landmark,
          ),
        _InfoRow(
          icon: Icons.location_city_rounded,
          label: 'City / village',
          value: join([a.city, a.pincode]),
        ),
        if (a.district != null || a.state != null)
          _InfoRow(
            icon: Icons.map_outlined,
            label: 'District / state',
            value: join([a.district, a.state]),
          ),
      ],
    );
  }
}

class _GiveLoanBar extends StatelessWidget {
  const _GiveLoanBar({required this.borrower});

  final BorrowerModel borrower;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(
        color: Colors.white,
        boxShadow: [
          BoxShadow(
            color: Color(0x140F172A),
            blurRadius: 16,
            offset: Offset(0, -4),
          ),
        ],
      ),
      child: SafeArea(
        top: false,
        minimum: const EdgeInsets.fromLTRB(16, 12, 16, 12),
        child: SizedBox(
          height: 52,
          child: FilledButton.icon(
            onPressed: () async {
              final profile = context.read<BorrowerProfileCubit>();
              final saved = await CreateLoanPage.open(
                context,
                borrower: borrower,
              );
              // New loan changes the totals; going back hands them to the list.
              if (saved != null && !profile.isClosed) profile.load();
            },
            style: FilledButton.styleFrom(
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(16),
              ),
            ),
            icon: const Icon(Icons.add_card_rounded, size: 20),
            label: const Text(
              'Give loan',
              style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700),
            ),
          ),
        ),
      ),
    );
  }
}
