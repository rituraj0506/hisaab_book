import 'package:equatable/equatable.dart';

/// The report PDFs the lender can make.
enum ReportType {
  expected(
    'expected',
    'Expected repayments',
    'Kishte due in a time, with what is paid and left',
  ),
  collection(
    'collection',
    'Collection',
    'Every payment received, and where it went',
  ),
  lent(
    'lent',
    'Loans given',
    'Loans given in a time, charges kept, money handed over',
  ),
  overdue(
    'overdue',
    'Overdue (late loans)',
    'Every late loan today, most days late first',
  ),
  par(
    'par',
    'Portfolio at Risk',
    'PAR 1+ / 30+ / 90+, late by days, late loans',
  ),
  kamai(
    'kamai',
    'Kamai (revenue)',
    'Interest, charges and penalty collected, month by month',
  );

  const ReportType(this.api, this.title, this.help);

  final String api;
  final String title;
  final String help;

  /// Needs a from–to range (the others are as of today, or a year for Kamai).
  bool get needsRange => this == expected || this == collection || this == lent;

  /// Rows from `GET /reports/statement`.
  bool get isStatement => needsRange || this == overdue;
}

/// Rows and totals of one statement report (shape depends on [type]).
class ReportStatement extends Equatable {
  const ReportStatement({
    required this.type,
    required this.asOf,
    this.from,
    this.to,
    required this.rows,
    required this.totals,
  });

  factory ReportStatement.fromJson(Map<String, dynamic> j) => ReportStatement(
    type: ReportType.values.firstWhere((t) => t.api == j['type']),
    asOf: DateTime.parse(j['asOf'] as String),
    from: j['from'] == null ? null : DateTime.parse(j['from'] as String),
    to: j['to'] == null ? null : DateTime.parse(j['to'] as String),
    rows: [
      for (final r in (j['rows'] as List? ?? const []))
        Map<String, dynamic>.from(r as Map),
    ],
    totals: Map<String, dynamic>.from(j['totals'] as Map? ?? const {}),
  );

  final ReportType type;
  final DateTime asOf;
  final DateTime? from;
  final DateTime? to;
  final List<Map<String, dynamic>> rows;
  final Map<String, dynamic> totals;

  @override
  List<Object?> get props => [type, asOf, from, to, rows, totals];
}
