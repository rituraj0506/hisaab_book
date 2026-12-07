import 'package:equatable/equatable.dart';

import '../loans/data/models/loan_preview.dart';
import '../payments/data/models/payment_models.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
int _int(Object? v) => (v as num?)?.toInt() ?? 0;

/// Money received on a loan (payments not undone), split by where it went.
class ReceivedTotals extends Equatable {
  const ReceivedTotals({
    this.count = 0,
    this.amount = 0,
    this.interest = 0,
    this.principal = 0,
    this.penalty = 0,
    this.charges = 0,
    this.discount = 0,
  });

  factory ReceivedTotals.fromJson(Object? v) {
    final m = v as Map<String, dynamic>? ?? const {};
    return ReceivedTotals(
      count: _int(m['count']),
      amount: _num(m['amount']),
      interest: _num(m['interest']),
      principal: _num(m['principal']),
      penalty: _num(m['penalty']),
      charges: _num(m['charges']),
      discount: _num(m['discount']),
    );
  }

  final int count;
  final double amount;
  final double interest;
  final double principal;
  final double penalty;
  final double charges;
  final double discount;

  @override
  List<Object?> get props => [
    count,
    amount,
    interest,
    principal,
    penalty,
    charges,
    discount,
  ];
}

/// One loan in a statement: the loan (with kishte), its ledger oldest first, money received.
class LoanStatementPart extends Equatable {
  const LoanStatementPart({
    required this.loan,
    required this.transactions,
    required this.received,
  });

  factory LoanStatementPart.fromJson(Map<String, dynamic> j) =>
      LoanStatementPart(
        loan: LoanPreview.fromJson(j['loan'] as Map<String, dynamic>),
        transactions: [
          for (final t in (j['transactions'] as List? ?? const []))
            LedgerEntry.fromJson(t as Map<String, dynamic>),
        ],
        received: ReceivedTotals.fromJson(j['received']),
      );

  final LoanPreview loan;
  final List<LedgerEntry> transactions;
  final ReceivedTotals received;

  /// Payments only (undone ones included, marked).
  List<LedgerEntry> get payments =>
      transactions.where((t) => t.type == LedgerType.payment).toList();

  @override
  List<Object?> get props => [loan, transactions, received];
}

/// A statement to share: one loan, or every loan of a borrower.
class Statement extends Equatable {
  const Statement({
    required this.asOf,
    required this.borrowerName,
    this.borrowerMobile,
    required this.parts,
    this.forBorrower = false,
  });

  factory Statement.forLoanJson(Map<String, dynamic> j) {
    final part = LoanStatementPart.fromJson(j);
    return Statement(
      asOf: DateTime.parse(j['asOf'] as String),
      borrowerName: part.loan.borrowerName ?? '',
      borrowerMobile: part.loan.borrowerMobile,
      parts: [part],
    );
  }

  factory Statement.forBorrowerJson(Map<String, dynamic> j) {
    final b = j['borrower'] as Map<String, dynamic>? ?? const {};
    return Statement(
      asOf: DateTime.parse(j['asOf'] as String),
      borrowerName: b['name'] as String? ?? '',
      borrowerMobile: b['mobile'] as String?,
      parts: [
        for (final p in (j['loans'] as List? ?? const []))
          LoanStatementPart.fromJson(p as Map<String, dynamic>),
      ],
      forBorrower: true,
    );
  }

  final DateTime asOf;
  final String borrowerName;
  final String? borrowerMobile;
  final List<LoanStatementPart> parts;

  /// Every loan of a borrower (else one loan).
  final bool forBorrower;

  double _sum(double Function(LoanStatementPart p) pick) =>
      (parts.fold<double>(0, (t, p) => t + pick(p)) * 100).round() / 100;

  double get loanAmount => _sum((p) => p.loan.principal);
  double get received => _sum((p) => p.received.amount);
  double get totalLeft => _sum((p) => p.loan.totalOutstanding);
  double get kishteLeft =>
      _sum((p) => p.loan.kishteLeft + p.loan.pendingCharges);
  double get penaltyLeft => _sum((p) => p.loan.penaltyLeft);
  double get interestLeft => _sum((p) => p.loan.interestSummary.left);
  double get lateAmount => _sum((p) => p.loan.overdueAmount);
  int get openLoans =>
      parts.where((p) => p.loan.status == LoanStatus.active).length;

  @override
  List<Object?> get props => [
    asOf,
    borrowerName,
    borrowerMobile,
    parts,
    forBorrower,
  ];
}
