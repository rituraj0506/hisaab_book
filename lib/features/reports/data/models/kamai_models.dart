import 'package:equatable/equatable.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// Kamai bars by month (of one year) or by year.
enum KamaiPeriod { month, year }

/// Interest, charges and penalty collected in one month or year.
class KamaiBar extends Equatable {
  const KamaiBar({
    required this.key,
    required this.label,
    required this.from,
    required this.to,
    this.current = false,
    this.future = false,
    this.interest = 0,
    this.charges = 0,
    this.penalty = 0,
    this.total = 0,
    this.expected,
  });

  factory KamaiBar.fromJson(Map<String, dynamic> j) => KamaiBar(
    key: j['key'] as String,
    label: j['label'] as String,
    from: _date(j['from'])!,
    to: _date(j['to'])!,
    current: j['current'] == true,
    future: j['future'] == true,
    interest: _num(j['interest']),
    charges: _num(j['charges']),
    penalty: _num(j['penalty']),
    total: _num(j['total']),
    expected: j['expected'] == null ? null : _num(j['expected']),
  );

  /// "2027-01" or "2027".
  final String key;

  /// "Jan" or "2027".
  final String label;
  final DateTime from;
  final DateTime to;

  /// Holds today.
  final bool current;

  /// Not started yet.
  final bool future;
  final double interest;
  final double charges;
  final double penalty;
  final double total;

  /// Current bar only: kamai if every kisht due this month is paid.
  final double? expected;

  @override
  List<Object?> get props => [
    key,
    label,
    from,
    to,
    current,
    future,
    interest,
    charges,
    penalty,
    total,
    expected,
  ];
}

class KamaiReport extends Equatable {
  const KamaiReport({
    required this.period,
    this.year,
    required this.firstYear,
    required this.lastYear,
    required this.bars,
    required this.total,
    this.from,
    this.to,
  });

  factory KamaiReport.fromJson(Map<String, dynamic> j) {
    final years = j['years'] as Map<String, dynamic>? ?? const {};
    final now = DateTime.now().year;
    final t = j['total'] as Map<String, dynamic>? ?? const {};
    return KamaiReport(
      period: j['period'] == 'year' ? KamaiPeriod.year : KamaiPeriod.month,
      year: (j['year'] as num?)?.toInt(),
      firstYear: (years['first'] as num?)?.toInt() ?? now,
      lastYear: (years['last'] as num?)?.toInt() ?? now,
      from: _date(j['from']),
      to: _date(j['to']),
      bars: [
        for (final b in (j['bars'] as List? ?? const []))
          KamaiBar.fromJson(b as Map<String, dynamic>),
      ],
      total: KamaiBar(
        key: 'total',
        label: 'Total',
        from: DateTime(0),
        to: DateTime(0),
        interest: _num(t['interest']),
        charges: _num(t['charges']),
        penalty: _num(t['penalty']),
        total: _num(t['total']),
      ),
    );
  }

  final KamaiPeriod period;

  /// The year shown (month view only).
  final int? year;
  final int firstYear;
  final int lastYear;

  /// A from–to report (owner, 18 Dec 2026): month bars inside these dates.
  final DateTime? from;
  final DateTime? to;
  final List<KamaiBar> bars;

  /// All bars added up (interest, charges, penalty, total).
  final KamaiBar total;

  KamaiBar? get current {
    for (final b in bars) {
      if (b.current) return b;
    }
    return null;
  }

  @override
  List<Object?> get props => [period, year, firstYear, lastYear, bars, total];
}
