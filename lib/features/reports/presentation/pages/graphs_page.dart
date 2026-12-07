import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../../core/routes/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/theme/app_theme.dart';
import '../../data/models/monthly_models.dart';
import '../../domain/reports_repository.dart';

/// Pie colours, in a fixed order (checked for colour-blind safety around the ring).
const pieColors = {
  MonthlyPart.principal: Color(0xFF257DE0), // blue
  MonthlyPart.interest: Color(0xFFF47230), // orange
  MonthlyPart.penalty: Color(0xFF00B894), // aqua
  MonthlyPart.charges: Color(0xFFF2A600), // yellow
};

/// Graphs: one month's money in as a pie (principal, interest, penalty, charges).
class GraphsPage extends StatefulWidget {
  const GraphsPage({super.key, this.today});

  /// Tests pin "today"; the app uses the real date.
  final DateTime? today;

  static Future<void> open(BuildContext context) =>
      Navigator.of(context).pushNamed(AppRoutes.graphs);

  @override
  State<GraphsPage> createState() => _GraphsPageState();
}

class _GraphsPageState extends State<GraphsPage> {
  late DateTime _month = DateTime(_today.year, _today.month);
  MonthlyReport? _report;
  String? _error;
  bool _loading = true;
  MonthlyPart? _picked;
  int _asked = 0;

  DateTime get _today => widget.today ?? DateTime.now();

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final ask = ++_asked;
    setState(() {
      _loading = true;
      _error = null;
      _picked = null;
    });
    try {
      final r = await context.read<ReportsRepository>().monthly(_month);
      if (!mounted || ask != _asked) return; // a newer month was asked meanwhile
      setState(() {
        _report = r;
        _loading = false;
      });
    } catch (e) {
      if (!mounted || ask != _asked) return;
      setState(() {
        _loading = false;
        _error = e is ApiException
            ? e.message
            : 'Could not load the graph. Check your internet and try again.';
      });
    }
  }

  void _go(int by) {
    _month = DateTime(_month.year, _month.month + by);
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final r = _report;
    final first = r?.firstMonth;
    final last = r?.lastMonth ?? DateTime(_today.year, _today.month);
    final canBack = !_loading && first != null && _month.isAfter(first);
    final canNext = !_loading && _month.isBefore(last);
    return Scaffold(
      backgroundColor: AppColors.background,
      appBar: AppBar(
        title: const Text(
          'Graphs',
          style: TextStyle(fontWeight: FontWeight.w800),
        ),
        backgroundColor: AppColors.surface,
        surfaceTintColor: Colors.transparent,
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 40),
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: 'Previous month',
                  onPressed: canBack ? () => _go(-1) : null,
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
                SizedBox(
                  width: 150,
                  child: Text(
                    AppTheme.monthYear(_month),
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w800,
                      color: AppColors.textPrimary,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Next month',
                  onPressed: canNext ? () => _go(1) : null,
                  icon: const Icon(Icons.chevron_right_rounded),
                ),
              ],
            ),
            const SizedBox(height: 10),
            _card(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _card({required Widget child}) => Container(
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(22),
      boxShadow: const [
        BoxShadow(color: Color(0x120F172A), blurRadius: 20, offset: Offset(0, 6)),
      ],
    ),
    child: child,
  );

  Widget _body() {
    if (_loading) {
      return const SizedBox(
        height: 260,
        child: Center(child: CircularProgressIndicator()),
      );
    }
    if (_error != null) {
      return Column(
        children: [
          const SizedBox(height: 24),
          Text(
            _error!,
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.danger),
          ),
          const SizedBox(height: 12),
          FilledButton(onPressed: _load, child: const Text('Try again')),
          const SizedBox(height: 24),
        ],
      );
    }
    final r = _report!;
    if (r.isEmpty) {
      return const SizedBox(
        height: 220,
        child: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(Icons.pie_chart_outline_rounded, size: 48, color: AppColors.textMuted),
              SizedBox(height: 10),
              Text(
                'No payments in this month.',
                style: TextStyle(color: AppColors.textSecondary),
              ),
            ],
          ),
        ),
      );
    }
    final pct = r.percents;
    final picked = _picked;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Center(
          child: MonthlyPie(
            report: r,
            picked: picked,
            onPick: (p) => setState(() => _picked = p == _picked ? null : p),
          ),
        ),
        const SizedBox(height: 18),
        for (final p in MonthlyPart.values)
          _LegendRow(
            part: p,
            amount: r.parts[p] ?? 0,
            percent: pct[p] ?? 0,
            picked: picked == p,
            faded: picked != null && picked != p,
            onTap: () => setState(() => _picked = p == _picked ? null : p),
          ),
        const Divider(height: 24),
        Row(
          children: [
            const Expanded(
              child: Text(
                'Profit (interest + penalty + charges)',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
            ),
            Text(
              AppTheme.rupees(r.profit),
              style: const TextStyle(
                fontWeight: FontWeight.w800,
                color: AppColors.success,
              ),
            ),
          ],
        ),
        const SizedBox(height: 6),
        Text(
          '${r.payments} ${r.payments == 1 ? 'payment' : 'payments'} · '
          '${r.loans} ${r.loans == 1 ? 'loan' : 'loans'}',
          style: const TextStyle(color: AppColors.textSecondary),
        ),
        const SizedBox(height: 10),
        const Text(
          'Only money received in this month. Charges or interest cut from the '
          'loan amount when giving a loan are in the Profit report, not here.',
          style: TextStyle(fontSize: 12, color: AppColors.textMuted),
        ),
      ],
    );
  }
}

class _LegendRow extends StatelessWidget {
  const _LegendRow({
    required this.part,
    required this.amount,
    required this.percent,
    required this.picked,
    required this.faded,
    required this.onTap,
  });

  final MonthlyPart part;
  final double amount;
  final int percent;
  final bool picked;
  final bool faded;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
      fontWeight: picked ? FontWeight.w800 : FontWeight.w600,
      color: faded ? AppColors.textMuted : AppColors.textPrimary,
    );
    final share = amount > 0 && percent == 0 ? '<1%' : '$percent%';
    return InkWell(
      onTap: onTap,
      borderRadius: BorderRadius.circular(10),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 4),
        child: Row(
          children: [
            Container(
              width: 12,
              height: 12,
              decoration: BoxDecoration(
                color: pieColors[part]!.withValues(alpha: faded ? 0.35 : 1),
                borderRadius: BorderRadius.circular(3),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(child: Text(part.label, style: style)),
            Text(AppTheme.rupees(amount), style: style),
            SizedBox(
              width: 52,
              child: Text(
                share,
                textAlign: TextAlign.right,
                style: style.copyWith(color: AppColors.textSecondary),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// The ring: one slice per part with money, a thin white gap between slices,
/// the total (or the picked part) in the middle. Tap a slice to pick it.
class MonthlyPie extends StatelessWidget {
  const MonthlyPie({
    super.key,
    required this.report,
    this.picked,
    this.onPick,
    this.size = 220,
  });

  final MonthlyReport report;
  final MonthlyPart? picked;
  final ValueChanged<MonthlyPart>? onPick;
  final double size;

  /// The part under [local] (a point in the pie box), or null (hole / outside).
  MonthlyPart? partAt(Offset local) {
    final c = Offset(size / 2, size / 2);
    final d = local - c;
    final r = d.distance;
    if (r > size / 2 || r < size / 2 - MonthlyPiePainter.thickness - 6) {
      return null;
    }
    // Angle from 12 o'clock, clockwise, 0..1.
    var a = (math.atan2(d.dy, d.dx) + math.pi / 2) / (2 * math.pi);
    if (a < 0) a += 1;
    var start = 0.0;
    for (final p in MonthlyPart.values) {
      final share = (report.parts[p] ?? 0) / report.total;
      if (share <= 0) continue;
      if (a >= start && a < start + share) return p;
      start += share;
    }
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final p = picked;
    final pct = report.percents;
    return Semantics(
      label:
          'Money in, ${report.label}: ${AppTheme.rupees(report.total)}. '
          '${MonthlyPart.values.map((x) => '${x.label} ${AppTheme.rupees(report.parts[x] ?? 0)}').join(', ')}.',
      excludeSemantics: true,
      child: GestureDetector(
        onTapUp: onPick == null
            ? null
            : (d) {
                final hit = partAt(d.localPosition);
                if (hit != null) onPick!(hit);
              },
        child: SizedBox.square(
          dimension: size,
          child: CustomPaint(
            painter: MonthlyPiePainter(report: report, picked: p),
            child: Center(
              child: SizedBox(
                width: size - 2 * MonthlyPiePainter.thickness - 24,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      p == null
                          ? AppTheme.rupees(report.total)
                          : AppTheme.rupees(report.parts[p] ?? 0),
                      key: const Key('pie-center-amount'),
                      textAlign: TextAlign.center,
                      style: const TextStyle(
                        fontSize: 22,
                        fontWeight: FontWeight.w800,
                        color: AppColors.textPrimary,
                      ),
                    ),
                    Text(
                      p == null ? 'collected' : '${p.label} · ${pct[p]}%',
                      textAlign: TextAlign.center,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class MonthlyPiePainter extends CustomPainter {
  MonthlyPiePainter({required this.report, this.picked});

  final MonthlyReport report;
  final MonthlyPart? picked;

  static const double thickness = 30;

  /// White gap between slices, in pixels along the ring.
  static const double gap = 2;

  @override
  void paint(Canvas canvas, Size size) {
    final radius = size.shortestSide / 2 - thickness / 2;
    final rect = Rect.fromCircle(center: size.center(Offset.zero), radius: radius);
    final slices = [
      for (final p in MonthlyPart.values)
        if ((report.parts[p] ?? 0) > 0) (p, report.parts[p]! / report.total),
    ];
    final gapAngle = slices.length > 1 ? gap / radius : 0.0;
    var start = -math.pi / 2;
    for (final (part, share) in slices) {
      final sweep = share * 2 * math.pi;
      final paint = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = part == picked ? thickness + 6 : thickness
        ..color = pieColors[part]!.withValues(
          alpha: picked != null && picked != part ? 0.35 : 1,
        );
      final draw = math.max(sweep - gapAngle, 0.002);
      canvas.drawArc(rect, start + gapAngle / 2, draw, false, paint);
      start += sweep;
    }
  }

  @override
  bool shouldRepaint(MonthlyPiePainter old) =>
      old.report != report || old.picked != picked;
}
