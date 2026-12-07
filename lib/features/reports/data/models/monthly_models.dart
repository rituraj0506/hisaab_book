import 'package:equatable/equatable.dart';

/// One part of the money that came in during a month (a pie slice).
enum MonthlyPart {
  principal('Principal'),
  interest('Interest'),
  penalty('Penalty'),
  charges('Charges');

  const MonthlyPart(this.label);
  final String label;
}

/// GET /reports/monthly: one month's collection, split for the Graphs pie.
class MonthlyReport extends Equatable {
  const MonthlyReport({
    required this.month,
    required this.label,
    required this.current,
    required this.firstMonth,
    required this.lastMonth,
    required this.parts,
    required this.total,
    required this.profit,
    required this.payments,
    required this.loans,
  });

  /// First day of the month.
  final DateTime month;

  /// "Apr 2025".
  final String label;
  final bool current;

  /// Earliest month with a payment, and this month (limits of the arrows).
  final DateTime firstMonth;
  final DateTime lastMonth;

  /// Amount of each part, in rupees (always all four, in [MonthlyPart] order).
  final Map<MonthlyPart, double> parts;
  final double total;

  /// Interest + penalty + charges received.
  final double profit;
  final int payments;
  final int loans;

  bool get isEmpty => total <= 0;

  /// Whole-number share of each part; the shares add up to 100 (largest remainder).
  Map<MonthlyPart, int> get percents {
    if (isEmpty) return {for (final p in MonthlyPart.values) p: 0};
    final exact = {
      for (final p in MonthlyPart.values) p: (parts[p] ?? 0) * 100 / total,
    };
    final out = {for (final e in exact.entries) e.key: e.value.floor()};
    var left = 100 - out.values.fold(0, (a, b) => a + b);
    final byRemainder = MonthlyPart.values.toList()
      ..sort((a, b) => (exact[b]! - out[b]!).compareTo(exact[a]! - out[a]!));
    for (final p in byRemainder) {
      if (left <= 0) break;
      if ((parts[p] ?? 0) <= 0) continue;
      out[p] = out[p]! + 1;
      left--;
    }
    return out;
  }

  static DateTime _ym(String s) => DateTime(
    int.parse(s.substring(0, 4)),
    int.parse(s.substring(5, 7)),
  );

  factory MonthlyReport.fromJson(Map<String, dynamic> j) {
    final c = Map<String, dynamic>.from(j['collected'] as Map? ?? const {});
    double n(Object? v) => (v as num?)?.toDouble() ?? 0;
    return MonthlyReport(
      month: _ym(j['month'] as String),
      label: j['label'] as String? ?? '',
      current: j['current'] as bool? ?? false,
      firstMonth: _ym(j['firstMonth'] as String? ?? j['month'] as String),
      lastMonth: _ym(j['lastMonth'] as String? ?? j['month'] as String),
      parts: {for (final p in MonthlyPart.values) p: n(c[p.name])},
      total: n(c['total']),
      profit: n(j['profit']),
      payments: (j['payments'] as num?)?.toInt() ?? 0,
      loans: (j['loans'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  List<Object?> get props => [
    month,
    label,
    current,
    firstMonth,
    lastMonth,
    parts,
    total,
    profit,
    payments,
    loans,
  ];
}
