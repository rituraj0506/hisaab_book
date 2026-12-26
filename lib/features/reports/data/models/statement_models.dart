import 'package:equatable/equatable.dart';

/// The report PDFs the lender can make.
enum ReportType {
  expected(
    'expected',
    'Expected repayments',
    'EMIs due in a time, with what is paid and left',
  ),
  collection(
    'collection',
    'Collection',
    'Every payment received, and where it went',
  ),
  employees(
    'employees',
    'Collection by employee',
    'Who collected how much, and what waits for approval',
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
  interest(
    'interest',
    'Interest (by customer)',
    'Each customer: interest total, paid, waived and left',
  ),
  penalty(
    'penalty',
    'Penalty (by customer)',
    'Each customer: penalty total, paid, waived and left',
  ),
  par(
    'par',
    'Portfolio at Risk',
    'PAR 1+ / 30+ / 90+, late by days, late loans',
  ),
  kamai(
    'kamai',
    'Profit',
    'Interest, charges and penalty collected, month by month',
  );

  const ReportType(this.api, this.title, this.help);

  /// What an employee can download (client, 26 Dec 2026).
  static const staff = [expected, overdue, penalty];

  final String api;
  final String title;
  final String help;

  /// Needs a from–to range (the others are as of today, or a year for Kamai).
  bool get needsRange => this == expected || this == collection || this == lent;

  /// Rows from `GET /reports/statement`.
  bool get isStatement => needsRange || this == overdue || hasScope;

  /// Open loans only, or all loans (interest and penalty reports).
  bool get hasScope => this == interest || this == penalty;

  /// Dates are optional (owner, 18 Dec 2026): "All time" = as of today, as before.
  bool get timeOptional => this == overdue || hasScope;

  /// Shows the time chips on the Download reports page.
  bool get hasTime =>
      needsRange || timeOptional || this == kamai || this == employees;
}

/// Expected repayments: which EMIs to list (owner, 18 Dec 2026).
/// Unpaid = anything left, so a part-paid EMI is unpaid.
enum ExpectedShow {
  all('All'),
  paid('Paid'),
  unpaid('Unpaid');

  const ExpectedShow(this.label);

  final String label;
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
    this.customers = const [],
    this.allLoans = false,
    this.show = ExpectedShow.all,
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
    customers: [
      for (final c in (j['customers'] as List? ?? const []))
        Map<String, dynamic>.from(c as Map),
    ],
    allLoans: j['scope'] == 'all',
    show: ExpectedShow.values.firstWhere(
      (s) => s.name == j['show'],
      orElse: () => ExpectedShow.all,
    ),
  );

  final ReportType type;
  final DateTime asOf;
  final DateTime? from;
  final DateTime? to;
  final List<Map<String, dynamic>> rows;
  final Map<String, dynamic> totals;

  /// Interest / penalty reports: one subtotal per customer, in row order.
  final List<Map<String, dynamic>> customers;

  /// Interest / penalty reports: closed loans included.
  final bool allLoans;

  /// Expected repayments: all, paid only or unpaid only.
  final ExpectedShow show;

  @override
  List<Object?> get props => [
    type,
    asOf,
    from,
    to,
    rows,
    totals,
    customers,
    allLoans,
    show,
  ];
}
