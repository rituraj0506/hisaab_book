import 'package:equatable/equatable.dart';

import '../../../loans/data/models/loan_preview.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
int _int(Object? v) => (v as num?)?.toInt() ?? 0;

/// PAR N+: loans N or more days late, their whole balance, and its share of the book.
class ParLevel extends Equatable {
  const ParLevel({
    required this.days,
    this.count = 0,
    this.amount = 0,
    this.percent = 0,
  });

  factory ParLevel.fromJson(Map<String, dynamic> j) => ParLevel(
    days: _int(j['days']),
    count: _int(j['count']),
    amount: _num(j['amount']),
    percent: _num(j['percent']),
  );

  final int days;
  final int count;
  final double amount;
  final double percent;

  @override
  List<Object?> get props => [days, count, amount, percent];
}

/// One ageing bucket: not late, 1–30, 31–60, 61–90, 91–180, 180+ days.
class ParBucket extends Equatable {
  const ParBucket({
    required this.key,
    required this.label,
    this.count = 0,
    this.overdueAmount = 0,
    this.balance = 0,
    this.percent = 0,
  });

  factory ParBucket.fromJson(Map<String, dynamic> j) => ParBucket(
    key: j['key'] as String,
    label: j['label'] as String,
    count: _int(j['count']),
    overdueAmount: _num(j['overdueAmount']),
    balance: _num(j['balance']),
    percent: _num(j['percent']),
  );

  /// "current", "1-30", … "180+".
  final String key;
  final String label;
  final int count;
  final double overdueAmount;
  final double balance;
  final double percent;

  @override
  List<Object?> get props => [
    key,
    label,
    count,
    overdueAmount,
    balance,
    percent,
  ];
}

/// A loan in the PAR list.
class ParItem extends Equatable {
  const ParItem({
    required this.loan,
    required this.days,
    required this.bucket,
    this.overdueAmount = 0,
    this.balance = 0,
  });

  factory ParItem.fromJson(Map<String, dynamic> j) => ParItem(
    loan: LoanPreview.fromJson(j['loan'] as Map<String, dynamic>),
    days: _int(j['days']),
    bucket: j['bucket'] as String? ?? '',
    overdueAmount: _num(j['overdueAmount']),
    balance: _num(j['balance']),
  );

  final LoanPreview loan;
  final int days;
  final String bucket;
  final double overdueAmount;

  /// Everything still owed on the loan (all of it counts as at risk).
  final double balance;

  @override
  List<Object?> get props => [loan.id, days, bucket, overdueAmount, balance];
}

class ParReport extends Equatable {
  const ParReport({
    required this.bookAmount,
    required this.bookCount,
    required this.levels,
    required this.buckets,
    this.bucket,
    required this.items,
  });

  factory ParReport.fromJson(Map<String, dynamic> j) {
    final book = j['loanBook'] as Map<String, dynamic>? ?? const {};
    return ParReport(
      bookAmount: _num(book['amount']),
      bookCount: _int(book['count']),
      levels: [
        for (final p in (j['par'] as List? ?? const []))
          ParLevel.fromJson(p as Map<String, dynamic>),
      ],
      buckets: [
        for (final b in (j['buckets'] as List? ?? const []))
          ParBucket.fromJson(b as Map<String, dynamic>),
      ],
      bucket: j['bucket'] as String?,
      items: [
        for (final i in (j['items'] as List? ?? const []))
          ParItem.fromJson(i as Map<String, dynamic>),
      ],
    );
  }

  /// Everything still owed on open loans, and how many.
  final double bookAmount;
  final int bookCount;

  /// PAR 1+, 30+, 90+.
  final List<ParLevel> levels;
  final List<ParBucket> buckets;

  /// Bucket the list was narrowed to (null = every late loan).
  final String? bucket;
  final List<ParItem> items;

  @override
  List<Object?> get props => [
    bookAmount,
    bookCount,
    levels,
    buckets,
    bucket,
    items,
  ];
}
