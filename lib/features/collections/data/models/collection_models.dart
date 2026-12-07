import 'package:equatable/equatable.dart';

import '../../../loans/data/models/loan_preview.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
int _int(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// The three lists on the Collections screen.
enum CollectionView {
  today('today'),
  overdue('overdue'),
  upcoming('upcoming');

  const CollectionView(this.api);

  final String api;
}

/// How many loans and how much money.
class CollectionTotal extends Equatable {
  const CollectionTotal({this.count = 0, this.amount = 0});

  factory CollectionTotal.fromJson(Object? j) {
    final m = j as Map<String, dynamic>? ?? const {};
    return CollectionTotal(count: _int(m['count']), amount: _num(m['amount']));
  }

  final int count;
  final double amount;

  @override
  List<Object?> get props => [count, amount];
}

class CollectionSummary extends Equatable {
  const CollectionSummary({
    this.today = const CollectionTotal(),
    this.overdue = const CollectionTotal(),
    this.upcoming = const CollectionTotal(),
    this.collectedToday = const CollectionTotal(),
  });

  factory CollectionSummary.fromJson(Map<String, dynamic> j) =>
      CollectionSummary(
        today: CollectionTotal.fromJson(j['today']),
        overdue: CollectionTotal.fromJson(j['overdue']),
        upcoming: CollectionTotal.fromJson(j['upcoming']),
        collectedToday: CollectionTotal.fromJson(j['collectedToday']),
      );

  final CollectionTotal today;
  final CollectionTotal overdue;
  final CollectionTotal upcoming;

  /// Payments taken today (undone ones left out). Count = payments, not loans.
  final CollectionTotal collectedToday;

  CollectionTotal of(CollectionView v) => switch (v) {
    CollectionView.today => today,
    CollectionView.overdue => overdue,
    CollectionView.upcoming => upcoming,
  };

  @override
  List<Object?> get props => [today, overdue, upcoming, collectedToday];
}

/// One open loan on the Collections screen.
class CollectionItem extends Equatable {
  const CollectionItem({
    required this.loan,
    this.overdueAmount = 0,
    this.overdueCount = 0,
    this.overdueDays = 0,
    this.dueTodayAmount = 0,
    this.upcomingAmount = 0,
    this.upcomingCount = 0,
    this.upcomingFrom,
    this.charges = 0,
    this.penalty = 0,
    this.collectNow = 0,
  });

  factory CollectionItem.fromJson(Map<String, dynamic> j) {
    final overdue = j['overdue'] as Map<String, dynamic>? ?? const {};
    final today = j['dueToday'] as Map<String, dynamic>? ?? const {};
    final upcoming = j['upcoming'] as Map<String, dynamic>? ?? const {};
    return CollectionItem(
      loan: LoanPreview.fromJson(j['loan'] as Map<String, dynamic>),
      overdueAmount: _num(overdue['amount']),
      overdueCount: _int(overdue['count']),
      overdueDays: _int(overdue['days']),
      dueTodayAmount: _num(today['amount']),
      upcomingAmount: _num(upcoming['amount']),
      upcomingCount: _int(upcoming['count']),
      upcomingFrom: _date(upcoming['nextDueOn']),
      charges: _num(j['charges']),
      penalty: _num(j['penalty']),
      collectNow: _num(j['collectNow']),
    );
  }

  final LoanPreview loan;
  final double overdueAmount;
  final int overdueCount;
  final int overdueDays;
  final double dueTodayAmount;
  final double upcomingAmount;
  final int upcomingCount;
  final DateTime? upcomingFrom;

  /// Charges not paid yet (taken first from any payment, P13).
  final double charges;

  /// Penalty still to collect, shown apart and never in [collectNow] (owner, 6 Dec 2026).
  final double penalty;

  /// Charges + late + due today: what to take now to be up to date.
  final double collectNow;

  @override
  List<Object?> get props => [
    loan.id,
    overdueAmount,
    overdueCount,
    overdueDays,
    dueTodayAmount,
    upcomingAmount,
    upcomingCount,
    upcomingFrom,
    charges,
    penalty,
    collectNow,
  ];
}

class CollectionsData extends Equatable {
  const CollectionsData({
    required this.asOf,
    required this.view,
    required this.days,
    required this.summary,
    required this.items,
    int? total,
    this.nextCursor,
  }) : total = total ?? items.length;

  factory CollectionsData.fromJson(Map<String, dynamic> j) => CollectionsData(
    asOf: _date(j['asOf']) ?? DateTime.now(),
    view: CollectionView.values.firstWhere(
      (v) => v.api == j['view'],
      orElse: () => CollectionView.today,
    ),
    days: _int(j['days']),
    summary: CollectionSummary.fromJson(
      j['summary'] as Map<String, dynamic>? ?? const {},
    ),
    items: [
      for (final i in (j['items'] as List? ?? const []))
        CollectionItem.fromJson(i as Map<String, dynamic>),
    ],
    total: j['total'] == null ? null : _int(j['total']),
    nextCursor: j['nextCursor'] as String?,
  );

  /// This page followed by [next] (the page after it).
  CollectionsData followedBy(CollectionsData next) => CollectionsData(
    asOf: next.asOf,
    view: view,
    days: days,
    summary: next.summary,
    items: [...items, ...next.items],
    total: next.total,
    nextCursor: next.nextCursor,
  );

  final DateTime asOf;
  final CollectionView view;
  final int days;
  final CollectionSummary summary;
  final List<CollectionItem> items;

  /// Loans in this view (after search) on all pages.
  final int total;

  /// Give it back to get the next page; null on the last page.
  final String? nextCursor;

  @override
  List<Object?> get props => [
    asOf,
    view,
    days,
    summary,
    items,
    total,
    nextCursor,
  ];
}
