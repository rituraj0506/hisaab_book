import 'package:equatable/equatable.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;

enum PaymentMode {
  cash('Cash'),
  upi('UPI'),
  bank('Bank'),
  other('Other');

  const PaymentMode(this.label);
  final String label;

  static PaymentMode? fromJson(Object? v) {
    for (final m in values) {
      if (m.name == v) return m;
    }
    return null;
  }
}

/// What one kisht got from a payment.
class KishtSplit extends Equatable {
  const KishtSplit({
    required this.no,
    this.penalty = 0,
    this.interest = 0,
    this.principal = 0,
  });

  factory KishtSplit.fromJson(Map<String, dynamic> j) => KishtSplit(
    no: (j['no'] as num).toInt(),
    penalty: _num(j['penalty']),
    interest: _num(j['interest']),
    principal: _num(j['principal']),
  );

  final int no;
  final double penalty;
  final double interest;
  final double principal;

  double get total => penalty + interest + principal;

  @override
  List<Object?> get props => [no, penalty, interest, principal];
}

/// Where a payment went.
class PaymentSplit extends Equatable {
  const PaymentSplit({
    this.discount = 0,
    this.charges = 0,
    this.penalty = 0,
    this.interest = 0,
    this.principal = 0,
    this.kishte = const [],
  });

  factory PaymentSplit.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const PaymentSplit();
    return PaymentSplit(
      discount: _num(j['discount']),
      charges: _num(j['charges']),
      penalty: _num(j['penalty']),
      interest: _num(j['interest']),
      principal: _num(j['principal']),
      kishte: [
        for (final k in (j['kishte'] as List? ?? const []))
          KishtSplit.fromJson(k as Map<String, dynamic>),
      ],
    );
  }

  /// Settling early: interest let go.
  final double discount;
  final double charges;
  final double penalty;
  final double interest;
  final double principal;
  final List<KishtSplit> kishte;

  @override
  List<Object?> get props => [
    discount,
    charges,
    penalty,
    interest,
    principal,
    kishte,
  ];
}

/// POST /loans/:id/payments/preview: what a payment would do (nothing saved).
class PaymentPreview extends Equatable {
  const PaymentPreview({
    required this.amount,
    required this.date,
    required this.split,
    required this.closesLoan,
    required this.dueBefore,
    required this.dueAfter,
  });

  factory PaymentPreview.fromJson(Map<String, dynamic> j) => PaymentPreview(
    amount: _num(j['amount']),
    date: DateTime.parse(j['date'] as String),
    split: PaymentSplit.fromJson(j['allocation'] as Map<String, dynamic>?),
    closesLoan: j['closesLoan'] == true,
    dueBefore: _num(j['dueBefore']),
    dueAfter: _num(j['dueAfter']),
  );

  final double amount;
  final DateTime date;
  final PaymentSplit split;
  final bool closesLoan;
  final double dueBefore;
  final double dueAfter;

  @override
  List<Object?> get props => [
    amount,
    date,
    split,
    closesLoan,
    dueBefore,
    dueAfter,
  ];
}

/// What a payment is for (owner, 6 Dec 2026): the kisht, or only penalty.
/// `settle` = closing the loan early (everything at once).
enum PaymentPurpose {
  kisht,
  penalty,
  settle;

  static PaymentPurpose fromJson(Object? v) => switch (v) {
    'penalty' => penalty,
    'settle' => settle,
    _ => kisht,
  };
}

enum LedgerType {
  disbursal,
  payment,
  paymentReversal,
  penaltyAdded,
  penaltyWaived,
  loanCancelled;

  static LedgerType fromJson(Object? v) => switch (v) {
    'disbursal' => LedgerType.disbursal,
    'payment_reversal' => LedgerType.paymentReversal,
    'penalty_added' => LedgerType.penaltyAdded,
    'penalty_waived' => LedgerType.penaltyWaived,
    'loan_cancelled' => LedgerType.loanCancelled,
    _ => LedgerType.payment,
  };
}

/// One line of a loan's money history.
/// What was left on the loan right after a payment (kept with the payment, for its receipt).
class ReceiptBalance extends Equatable {
  const ReceiptBalance({
    this.kishteLeft = 0,
    this.penaltyLeft = 0,
    this.charges = 0,
    this.total = 0,
    this.closed = false,
    this.lateAmount = 0,
    this.lateCount = 0,
    this.nextDueOn,
    this.nextDueAmount,
  });

  static ReceiptBalance? fromJson(Object? v) {
    if (v is! Map<String, dynamic>) {
      return null; // payments saved before receipts existed
    }
    final late = v['late'] as Map<String, dynamic>? ?? const {};
    final next = v['nextDue'] as Map<String, dynamic>?;
    return ReceiptBalance(
      kishteLeft: _num(v['kishteLeft']),
      penaltyLeft: _num(v['penaltyLeft']),
      charges: _num(v['charges']),
      total: _num(v['total']),
      closed: v['closed'] == true,
      lateAmount: _num(late['amount']),
      lateCount: (late['count'] as num?)?.toInt() ?? 0,
      nextDueOn: next == null ? null : DateTime.parse(next['dueOn'] as String),
      nextDueAmount: next == null ? null : _num(next['amount']),
    );
  }

  final double kishteLeft;
  final double penaltyLeft;
  final double charges;
  final double total;
  final bool closed;
  final double lateAmount;
  final int lateCount;
  final DateTime? nextDueOn;
  final double? nextDueAmount;

  @override
  List<Object?> get props => [
    kishteLeft,
    penaltyLeft,
    charges,
    total,
    closed,
    lateAmount,
    lateCount,
    nextDueOn,
    nextDueAmount,
  ];
}

class LedgerEntry extends Equatable {
  const LedgerEntry({
    required this.id,
    required this.type,
    required this.date,
    required this.amount,
    this.mode,
    this.note,
    this.split,
    this.reversed = false,
    this.reason,
    this.canUndo = false,
    this.kishtNo,
    this.purpose = PaymentPurpose.kisht,
    this.receiptNo,
    this.balanceAfter,
    this.createdAt,
    this.collectedBy,
  });

  factory LedgerEntry.fromJson(Map<String, dynamic> j) => LedgerEntry(
    id: j['id'] as String,
    type: LedgerType.fromJson(j['type']),
    date: DateTime.parse(j['date'] as String),
    amount: _num(j['amount']),
    mode: PaymentMode.fromJson(j['mode']),
    note: j['note'] as String?,
    split: j['allocation'] == null
        ? null
        : PaymentSplit.fromJson(j['allocation'] as Map<String, dynamic>),
    reversed: j['reversed'] == true,
    reason: j['reason'] as String?,
    canUndo: j['canUndo'] == true,
    kishtNo: (j['kishtNo'] as num?)?.toInt(),
    purpose: PaymentPurpose.fromJson(j['purpose']),
    receiptNo: j['receiptNo'] as String?,
    balanceAfter: ReceiptBalance.fromJson(j['balanceAfter']),
    createdAt: j['createdAt'] is String
        ? DateTime.tryParse(j['createdAt'] as String)?.toLocal()
        : null,
    collectedBy: switch (j['collectedBy']) {
      {'name': final String name, 'receiptNo': final String no} => (
        name: name,
        receiptNo: no,
      ),
      _ => null,
    },
  );

  final String id;
  final LedgerType type;
  final DateTime date;
  final double amount;
  final PaymentMode? mode;
  final String? note;
  final PaymentSplit? split;

  /// A payment that was undone.
  final bool reversed;
  final String? reason;

  /// The latest payment, less than 7 days old.
  final bool canUndo;

  /// Penalty entries: which kisht (null for byaj loans).
  final int? kishtNo;

  /// Payments: kisht, penalty only, or settling early.
  final PaymentPurpose purpose;

  /// Payments: "R-0001" (null for payments saved before receipts existed).
  final String? receiptNo;

  /// Payments: what was left right after (null for older payments).
  final ReceiptBalance? balanceAfter;

  /// When it was saved (time of the receipt).
  final DateTime? createdAt;

  /// Payments: the employee who collected it and their receipt ("C-0001");
  /// null: the lender.
  final ({String name, String receiptNo})? collectedBy;

  @override
  List<Object?> get props => [
    id,
    type,
    date,
    amount,
    mode,
    note,
    split,
    reversed,
    reason,
    canUndo,
    kishtNo,
    purpose,
    receiptNo,
    balanceAfter,
    createdAt,
    collectedBy,
  ];
}

/// GET /loans/:id/settlement: what closing the loan on [date] takes.
class SettlementQuote extends Equatable {
  const SettlementQuote({
    required this.date,
    required this.charges,
    required this.penalty,
    required this.interest,
    required this.principal,
    required this.total,
    required this.maxDiscount,
  });

  factory SettlementQuote.fromJson(Map<String, dynamic> j) => SettlementQuote(
    date: DateTime.parse(j['date'] as String),
    charges: _num(j['charges']),
    penalty: _num(j['penalty']),
    interest: _num(j['interest']),
    principal: _num(j['principal']),
    total: _num(j['total']),
    maxDiscount: _num(j['maxDiscount']),
  );

  final DateTime date;
  final double charges;
  final double penalty;
  final double interest;
  final double principal;
  final double total;

  /// Most interest that can be let go.
  final double maxDiscount;

  @override
  List<Object?> get props => [
    date,
    charges,
    penalty,
    interest,
    principal,
    total,
    maxDiscount,
  ];
}
