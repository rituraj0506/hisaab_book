import 'package:equatable/equatable.dart';

import '../../../collections/data/models/collection_models.dart';
import '../../../loans/data/models/loan_preview.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
int _int(Object? v) => (v as num?)?.toInt() ?? 0;

/// Home screen numbers, all from `GET /dashboard` (real data, same maths as
/// the loan and Collections screens).
class DashboardSummaryModel extends Equatable {
  const DashboardSummaryModel({
    this.loanBook = 0,
    this.principal = 0,
    this.interest = 0,
    this.activeLoans = 0,
    this.borrowers = 0,
    this.borrowersWithLoans = 0,
    this.dueToday = const CollectionTotal(),
    this.overdue = const CollectionTotal(),
    this.upcoming = const CollectionTotal(),
    this.upcomingDays = 7,
    this.collectedToday = const CollectionTotal(),
    this.collectedThisMonth = const CollectionTotal(),
    this.givenThisMonth = const CollectionTotal(),
    this.recentLoans = const [],
    this.numberPending = 0,
    this.collectionsWaiting = const CollectionTotal(),
  });

  factory DashboardSummaryModel.fromJson(Map<String, dynamic> j) {
    final book = j['loanBook'] as Map<String, dynamic>? ?? const {};
    final borrowers = j['borrowers'] as Map<String, dynamic>? ?? const {};
    final upcoming = j['upcoming'] as Map<String, dynamic>? ?? const {};
    return DashboardSummaryModel(
      loanBook: _num(book['total']),
      principal: _num(book['principal']),
      interest: _num(book['interest']),
      activeLoans: _int(j['activeLoans']),
      borrowers: _int(borrowers['total']),
      borrowersWithLoans: _int(borrowers['withOpenLoans']),
      dueToday: CollectionTotal.fromJson(j['dueToday']),
      overdue: CollectionTotal.fromJson(j['overdue']),
      upcoming: CollectionTotal.fromJson(upcoming),
      upcomingDays: upcoming['days'] == null ? 7 : _int(upcoming['days']),
      collectedToday: CollectionTotal.fromJson(j['collectedToday']),
      collectedThisMonth: CollectionTotal.fromJson(j['collectedThisMonth']),
      givenThisMonth: CollectionTotal.fromJson(j['givenThisMonth']),
      numberPending: _int(j['numberPending']),
      collectionsWaiting: CollectionTotal.fromJson(j['collectionsWaiting']),
      recentLoans: [
        for (final l in (j['recentLoans'] as List? ?? const []))
          LoanPreview.fromJson(l as Map<String, dynamic>),
      ],
    );
  }

  /// Everything still owed on open loans.
  final double loanBook;

  /// Part of [loanBook] that is money lent out.
  final double principal;

  /// Rest of [loanBook]: interest / byaj, penalty, pending charges.
  final double interest;
  final int activeLoans;
  final int borrowers;
  final int borrowersWithLoans;
  final CollectionTotal dueToday;
  final CollectionTotal overdue;
  final CollectionTotal upcoming;
  final int upcomingDays;
  final CollectionTotal collectedToday;
  final CollectionTotal collectedThisMonth;

  /// Money handed over on loans given this month (cancelled loans left out).
  final CollectionTotal givenThisMonth;

  /// Open vehicle loans still waiting for their vehicle number.
  final int numberPending;

  /// Employees' collections waiting for approval (in none of the other numbers).
  final CollectionTotal collectionsWaiting;

  /// Latest 5 loans, any status.
  final List<LoanPreview> recentLoans;

  @override
  List<Object?> get props => [
    loanBook,
    principal,
    interest,
    activeLoans,
    borrowers,
    borrowersWithLoans,
    dueToday,
    overdue,
    upcoming,
    upcomingDays,
    collectedToday,
    collectedThisMonth,
    givenThisMonth,
    numberPending,
    collectionsWaiting,
    recentLoans,
  ];
}
