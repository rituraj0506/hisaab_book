import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../borrowers/presentation/widgets/borrowers_empty_state.dart';
import '../../../loans/presentation/widgets/loan_form_widgets.dart';
import '../../data/models/kamai_models.dart';
import '../cubits/par_cubit.dart';
import '../cubits/reports_cubit.dart';
import '../../data/models/statement_models.dart';
import 'employee_collections_view.dart';
import 'par_view.dart';
import 'report_pdf_page.dart';

/// Reports tab: Kamai, Portfolio at Risk, and collection by employee.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key});

  static const _monthNames = [
    'January',
    'February',
    'March',
    'April',
    'May',
    'June',
    'July',
    'August',
    'September',
    'October',
    'November',
    'December',
  ];

  /// "January 2027" or "2027".
  static String barTitle(KamaiBar b) => b.key.length == 7
      ? '${_monthNames[b.from.month - 1]} ${b.from.year}'
      : b.label;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

enum _Report { kamai, par, employees }

class _ReportsPageState extends State<ReportsPage> {
  var _report = _Report.kamai;

  void _show(_Report r) {
    if (r == _report) return;
    setState(() => _report = r);
    if (r == _Report.par) context.read<ParCubit>().load();
  }

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      bottom: false,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 10),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Expanded(
                      child: Text(
                        'Reports',
                        style: TextStyle(
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          letterSpacing: -0.3,
                        ),
                      ),
                    ),
                    OutlinedButton.icon(
                      onPressed: () =>
                          ReportPdfPage.open(context, switch (_report) {
                            _Report.kamai => ReportType.kamai,
                            _Report.par => ReportType.par,
                            _Report.employees => ReportType.employees,
                          }),
                      // The theme makes outlined buttons full width; this one sits in a row.
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 40),
                        padding: const EdgeInsets.symmetric(horizontal: 14),
                      ),
                      icon: const Icon(Icons.download_rounded, size: 18),
                      label: const Text('Download'),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                // Wraps on narrow phones and with large text.
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    _ReportTab(
                      label: 'Profit',
                      icon: Icons.trending_up_rounded,
                      selected: _report == _Report.kamai,
                      onTap: () => _show(_Report.kamai),
                    ),
                    _ReportTab(
                      label: 'Risk (PAR)',
                      icon: Icons.shield_outlined,
                      selected: _report == _Report.par,
                      onTap: () => _show(_Report.par),
                    ),
                    _ReportTab(
                      label: 'Employees',
                      icon: Icons.badge_outlined,
                      selected: _report == _Report.employees,
                      onTap: () => _show(_Report.employees),
                    ),
                  ],
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (_report) {
              _Report.kamai => const KamaiView(),
              _Report.par => const ParView(),
              _Report.employees => const EmployeeCollectionsView(),
            },
          ),
        ],
      ),
    );
  }
}

class _ReportTab extends StatelessWidget {
  const _ReportTab({
    required this.label,
    required this.icon,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final color = selected ? Colors.white : AppColors.textSecondary;
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? AppColors.navy : AppColors.surfaceMuted,
        borderRadius: BorderRadius.circular(999),
        child: InkWell(
          borderRadius: BorderRadius.circular(999),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(icon, size: 17, color: color),
                const SizedBox(width: 6),
                Text(
                  label,
                  style: TextStyle(fontWeight: FontWeight.w700, color: color),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Kamai (interest + charges + penalty collected) by month or year.
class KamaiView extends StatelessWidget {
  const KamaiView({super.key});

  @override
  Widget build(BuildContext context) {
    return BlocBuilder<ReportsCubit, ReportsState>(
      builder: (context, state) {
        final cubit = context.read<ReportsCubit>();
        final k = state.kamai;
        if (k == null && state.status == ReportsStatus.failure) {
          return BorrowersErrorState(
            message: state.errorMessage,
            onRetry: cubit.load,
          );
        }
        return RefreshIndicator(
          onRefresh: cubit.load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 120),
            children: [
              const Text(
                'Profit = interest + charges + penalty collected. Principal coming back is not profit.',
                style: TextStyle(fontSize: 13, color: AppColors.textMuted),
              ),
              const SizedBox(height: 14),
              Wrap(
                alignment: WrapAlignment.spaceBetween,
                crossAxisAlignment: WrapCrossAlignment.center,
                runSpacing: 6,
                children: [
                  SegmentedButton<KamaiPeriod>(
                    segments: const [
                      ButtonSegment(
                        value: KamaiPeriod.month,
                        label: Text('Monthly'),
                      ),
                      ButtonSegment(
                        value: KamaiPeriod.year,
                        label: Text('Yearly'),
                      ),
                    ],
                    selected: {state.period},
                    showSelectedIcon: false,
                    onSelectionChanged: (s) => cubit.setPeriod(s.first),
                  ),
                  if (state.period == KamaiPeriod.month &&
                      k != null &&
                      k.year != null)
                    _YearSwitch(
                      year: k.year!,
                      canBack: k.year! > k.firstYear,
                      canNext: k.year! < k.lastYear,
                      onChange: cubit.setYear,
                    ),
                ],
              ),
              const SizedBox(height: 14),
              if (k == null)
                const Padding(
                  padding: EdgeInsets.only(top: 80),
                  child: Center(child: CircularProgressIndicator()),
                )
              else ...[
                _TotalCard(report: k),
                const SizedBox(height: 14),
                _KamaiChart(
                  report: k,
                  onTap: (b) => KamaiBreakupSheet.show(context, b),
                ),
                if (state.status == ReportsStatus.failure &&
                    state.errorMessage != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 10),
                    child: Text(
                      state.errorMessage!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        );
      },
    );
  }
}

class _YearSwitch extends StatelessWidget {
  const _YearSwitch({
    required this.year,
    required this.canBack,
    required this.canNext,
    required this.onChange,
  });

  final int year;
  final bool canBack;
  final bool canNext;
  final ValueChanged<int> onChange;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton(
          tooltip: 'Previous year',
          onPressed: canBack ? () => onChange(year - 1) : null,
          icon: const Icon(Icons.chevron_left_rounded),
        ),
        Text(
          '$year',
          style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w800),
        ),
        IconButton(
          tooltip: 'Next year',
          onPressed: canNext ? () => onChange(year + 1) : null,
          icon: const Icon(Icons.chevron_right_rounded),
        ),
      ],
    );
  }
}

/// Kamai of the whole view, its split, and this month so far.
class _TotalCard extends StatelessWidget {
  const _TotalCard({required this.report});

  final KamaiReport report;

  @override
  Widget build(BuildContext context) {
    final t = report.total;
    final current = report.current;
    final title = report.period == KamaiPeriod.month
        ? 'Profit in ${report.year}'
        : 'Profit, all years';
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 16),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(22),
        gradient: const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFFF1F0FF), Color(0xFFE4E2FB)],
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: const TextStyle(
              fontSize: 13,
              fontWeight: FontWeight.w600,
              color: AppColors.textSecondary,
            ),
          ),
          const SizedBox(height: 2),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              inr(t.total),
              style: const TextStyle(
                fontSize: 28,
                fontWeight: FontWeight.w800,
                color: AppColors.navy,
                letterSpacing: -0.5,
              ),
            ),
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              _Chip('Interest', t.interest),
              _Chip('Charges', t.charges),
              _Chip('Penalty', t.penalty),
            ],
          ),
          if (current != null) ...[
            const SizedBox(height: 12),
            Text(
              current.expected != null && current.expected! > current.total
                  ? '${report.period == KamaiPeriod.month ? 'This month' : 'This year'} so far ${inr(current.total)} · '
                        '~${inr(current.expected!)} if every EMI due this month is paid'
                  : '${report.period == KamaiPeriod.month ? 'This month' : 'This year'} so far ${inr(current.total)}',
              style: const TextStyle(
                fontSize: 12.5,
                fontWeight: FontWeight.w600,
                color: AppColors.success,
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip(this.label, this.value);

  final String label;
  final double value;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text.rich(
        TextSpan(
          children: [
            TextSpan(
              text: '$label ',
              style: const TextStyle(color: AppColors.textMuted),
            ),
            TextSpan(
              text: inr(value),
              style: const TextStyle(fontWeight: FontWeight.w700),
            ),
          ],
        ),
        style: const TextStyle(fontSize: 12.5, color: AppColors.textPrimary),
      ),
    );
  }
}

/// One bar per month / year. Dark = collected; light behind the current bar =
/// expected. Tap a bar for its breakup.
class _KamaiChart extends StatelessWidget {
  const _KamaiChart({required this.report, required this.onTap});

  final KamaiReport report;
  final ValueChanged<KamaiBar> onTap;

  static const _plotHeight = 150.0;

  @override
  Widget build(BuildContext context) {
    final bars = report.bars;
    var max = 0.0;
    for (final b in bars) {
      max = [max, b.total, b.expected ?? 0].reduce((a, c) => a > c ? a : c);
    }
    final hasExpected = bars.any(
      (b) => b.expected != null && b.expected! > b.total,
    );
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 14, 12, 10),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFFEDEFF5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.only(left: 4),
            child: Text(
              report.period == KamaiPeriod.month
                  ? 'Profit by month'
                  : 'Profit by year',
              style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ),
          if (hasExpected) ...[
            const SizedBox(height: 6),
            const Padding(
              padding: EdgeInsets.only(left: 4),
              child: Wrap(
                spacing: 14,
                runSpacing: 4,
                children: [
                  _Key(color: AppColors.primary, label: 'Collected'),
                  _Key(
                    color: AppColors.primaryBorder,
                    label: 'Expected (this month)',
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 12),
          if (max == 0)
            const SizedBox(
              height: _plotHeight,
              child: Center(
                child: Text(
                  'No profit yet in this time.\nIt shows up when interest, charges or penalty come in.',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: AppColors.textMuted),
                ),
              ),
            )
          else
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                for (final b in bars)
                  Expanded(
                    child: _BarColumn(
                      key: ValueKey('kamai-bar-${b.key}'),
                      bar: b,
                      max: max,
                      height: _plotHeight,
                      showValue: b.current || bars.length <= 6,
                      onTap: () => onTap(b),
                    ),
                  ),
              ],
            ),
          if (max != 0) const Divider(height: 1, color: AppColors.border),
          if (max != 0)
            Row(
              children: [
                for (final b in bars)
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        b.label,
                        textAlign: TextAlign.center,
                        maxLines: 1,
                        overflow: TextOverflow.clip,
                        style: TextStyle(
                          fontSize: 10.5,
                          fontWeight: b.current
                              ? FontWeight.w800
                              : FontWeight.w500,
                          color: b.current
                              ? AppColors.textPrimary
                              : AppColors.textMuted,
                        ),
                      ),
                    ),
                  ),
              ],
            ),
          const SizedBox(height: 6),
          const Padding(
            padding: EdgeInsets.only(left: 4),
            child: Text(
              'Tap a bar to see the breakup',
              style: TextStyle(fontSize: 11.5, color: AppColors.textMuted),
            ),
          ),
        ],
      ),
    );
  }
}

class _Key extends StatelessWidget {
  const _Key({required this.color, required this.label});

  final Color color;
  final String label;

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Container(
          width: 10,
          height: 10,
          decoration: BoxDecoration(
            color: color,
            borderRadius: BorderRadius.circular(3),
          ),
        ),
        const SizedBox(width: 5),
        Text(
          label,
          style: const TextStyle(
            fontSize: 11.5,
            color: AppColors.textSecondary,
          ),
        ),
      ],
    );
  }
}

class _BarColumn extends StatelessWidget {
  const _BarColumn({
    super.key,
    required this.bar,
    required this.max,
    required this.height,
    required this.showValue,
    required this.onTap,
  });

  final KamaiBar bar;
  final double max;
  final double height;
  final bool showValue;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    double h(double v) =>
        v <= 0 ? 0 : (v / max * (height - 18)).clamp(3, height - 18);
    final expected = bar.expected ?? 0;
    return Semantics(
      button: true,
      label: '${ReportsPage.barTitle(bar)}: ${inr(bar.total)}',
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(6),
        child: SizedBox(
          height: height,
          child: Column(
            mainAxisAlignment: MainAxisAlignment.end,
            children: [
              if (showValue && bar.total > 0)
                FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(
                    AppTheme.rupees(bar.total),
                    style: const TextStyle(
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      color: AppColors.textSecondary,
                    ),
                  ),
                ),
              const SizedBox(height: 3),
              Stack(
                alignment: Alignment.bottomCenter,
                children: [
                  if (expected > bar.total)
                    _Fill(height: h(expected), color: AppColors.primaryBorder),
                  _Fill(height: h(bar.total), color: AppColors.primary),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Fill extends StatelessWidget {
  const _Fill({required this.height, required this.color});

  final double height;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 14,
      height: height,
      decoration: BoxDecoration(
        color: color,
        borderRadius: const BorderRadius.vertical(top: Radius.circular(4)),
      ),
    );
  }
}

/// Breakup of one bar: interest, charges, penalty.
class KamaiBreakupSheet extends StatelessWidget {
  const KamaiBreakupSheet({super.key, required this.bar});

  final KamaiBar bar;

  static Future<void> show(BuildContext context, KamaiBar bar) =>
      showModalBottomSheet<void>(
        context: context,
        useSafeArea: true,
        backgroundColor: Colors.white,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (_) => KamaiBreakupSheet(bar: bar),
      );

  @override
  Widget build(BuildContext context) {
    final expected = bar.expected;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 24),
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
          const SizedBox(height: 14),
          Text(
            'Profit · ${ReportsPage.barTitle(bar)}',
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.w800),
          ),
          if (bar.future)
            const Text(
              'Not started yet',
              style: TextStyle(color: AppColors.textMuted),
            ),
          const SizedBox(height: 12),
          Container(
            padding: const EdgeInsets.fromLTRB(14, 10, 14, 10),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              children: [
                AmountLine(
                  label: 'Interest / byaj',
                  value: inr(bar.interest),
                  valueColor: AppColors.byaj,
                ),
                AmountLine(label: 'Charges (fees)', value: inr(bar.charges)),
                AmountLine(
                  label: 'Penalty',
                  value: inr(bar.penalty),
                  valueColor: AppColors.danger,
                ),
                const Divider(height: 16),
                AmountLine(
                  label: 'Profit collected',
                  value: inr(bar.total),
                  strong: true,
                ),
                if (expected != null)
                  AmountLine(
                    label: 'Expected if all due EMIs are paid',
                    value: '~${inr(expected)}',
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Counted on the day the money came in. Interest let go (discount, waiver) and principal are not profit.',
            style: TextStyle(fontSize: 12.5, color: AppColors.textMuted),
          ),
        ],
      ),
    );
  }
}
