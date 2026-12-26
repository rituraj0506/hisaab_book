import 'dart:math';

import 'package:equatable/equatable.dart';

import '../../../borrowers/data/models/borrower_model.dart'
    show BorrowerAddress;
import '../../../employees/data/models/employee_model.dart'
    show EmployeePermission;
import '../../../payments/data/models/payment_models.dart'
    show PaymentMode, PaymentPurpose;

// What the server sends an employee. There is no interest, principal or total
// left in it on purpose, so none of these classes can show one.

double _num(Object? v) => (v as num? ?? 0).toDouble();
int _int(Object? v) => (v as num? ?? 0).toInt();
DateTime? _day(Object? v) => v is String ? DateTime.parse(v) : null;
Map<String, dynamic> _map(Object? v) => v as Map<String, dynamic>? ?? const {};

/// How many borrowers, and how much in all.
class StaffTotal extends Equatable {
  const StaffTotal({this.count = 0, this.amount = 0});

  factory StaffTotal.fromJson(Map<String, dynamic> json) =>
      StaffTotal(count: _int(json['count']), amount: _num(json['amount']));

  final int count;
  final double amount;

  @override
  List<Object?> get props => [count, amount];
}

/// The employee's home.
class StaffHome extends Equatable {
  const StaffHome({
    required this.permissions,
    required this.borrowers,
    this.waiting = const StaffTotal(),
    this.dueToday,
    this.late,
    this.collectedToday,
  });

  factory StaffHome.fromJson(Map<String, dynamic> json) {
    final switches = _map(json['permissions']);
    final overview = json['overview'] as Map<String, dynamic>?;
    return StaffHome(
      permissions: {
        for (final p in EmployeePermission.values)
          if (switches[p.name] == true) p,
      },
      borrowers: _int(json['borrowers']),
      waiting: StaffTotal.fromJson(_map(json['waiting'])),
      dueToday: overview == null
          ? null
          : StaffTotal.fromJson(_map(overview['dueToday'])),
      late: overview == null
          ? null
          : StaffTotal.fromJson(_map(overview['late'])),
      collectedToday: overview == null
          ? null
          : StaffTotal.fromJson(_map(overview['collectedToday'])),
    );
  }

  /// Features the lender has switched on, as they are now.
  final Set<EmployeePermission> permissions;
  final int borrowers;

  /// Own collections the lender has not decided yet.
  final StaffTotal waiting;

  /// Null when Overview is switched off.
  final StaffTotal? dueToday;
  final StaffTotal? late;
  final StaffTotal? collectedToday;

  bool can(EmployeePermission p) => permissions.contains(p);

  @override
  List<Object?> get props => [
    permissions,
    borrowers,
    waiting,
    dueToday,
    late,
    collectedToday,
  ];
}

/// Late EMIs: amount, how many, and days since the oldest one.
class StaffLate extends Equatable {
  const StaffLate({this.amount = 0, this.count = 0, this.days = 0});

  factory StaffLate.fromJson(Map<String, dynamic> json) => StaffLate(
    amount: _num(json['amount']),
    count: _int(json['count']),
    days: _int(json['days']),
  );

  final double amount;
  final int count;
  final int days;

  @override
  List<Object?> get props => [amount, count, days];
}

/// One assigned borrower.
class StaffBorrower extends Equatable {
  const StaffBorrower({
    required this.id,
    required this.name,
    required this.mobile,
    this.village,
    this.openLoans = 0,
    this.dueToday = 0,
    this.late = const StaffLate(),
    this.penaltyDue = 0,
    this.nextDueOn,
    this.address = const BorrowerAddress(),
    this.loans = const [],
    this.canCollect = false,
    this.waiting = 0,
  });

  factory StaffBorrower.fromJson(Map<String, dynamic> json) => StaffBorrower(
    id: json['id'] as String,
    name: json['name'] as String,
    mobile: json['mobile'] as String,
    village: json['village'] as String?,
    openLoans: _int(json['openLoans']),
    dueToday: _num(json['dueToday']),
    late: StaffLate.fromJson(_map(json['late'])),
    penaltyDue: _num(json['penaltyDue']),
    nextDueOn: _day(json['nextDueOn']),
    address: BorrowerAddress.fromJson(_map(json['address'])),
    loans: [
      for (final l in json['loans'] as List<dynamic>? ?? const [])
        StaffLoan.fromJson(l as Map<String, dynamic>),
    ],
    canCollect: json['canCollect'] == true,
    waiting: _num(json['waiting']),
  );

  final String id;
  final String name;
  final String mobile;
  final String? village;
  final int openLoans;
  final double dueToday;
  final StaffLate late;
  final double penaltyDue;
  final DateTime? nextDueOn;

  /// Only on the borrower's own page.
  final BorrowerAddress address;
  final List<StaffLoan> loans;

  /// The lender has Collect payment switched on.
  final bool canCollect;

  /// Collected on all their loans but not approved yet.
  final double waiting;

  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty ||
        name.toLowerCase().contains(q) ||
        mobile.contains(q) ||
        (village ?? '').toLowerCase().contains(q);
  }

  @override
  List<Object?> get props => [
    id,
    name,
    mobile,
    village,
    openLoans,
    dueToday,
    late,
    penaltyDue,
    nextDueOn,
    address,
    loans,
    canCollect,
    waiting,
  ];
}

/// An EMI (or part of one) on a day.
typedef StaffEmi = ({DateTime dueOn, double amount});

/// One open loan: what to collect on it.
class StaffLoan extends Equatable {
  const StaffLoan({
    required this.id,
    required this.loanNumber,
    required this.kind,
    this.frequency,
    this.emiAmount = 0,
    this.dueToday = 0,
    this.nextDue,
    this.late = const StaffLate(),
    this.lateEmis = const [],
    this.penaltyDue = 0,
    this.waiting = 0,
    this.waitingPenalty = 0,
    this.collectFrom,
  });

  factory StaffLoan.fromJson(Map<String, dynamic> json) {
    StaffEmi emi(Map<String, dynamic> e) => (
      dueOn: DateTime.parse(e['dueOn'] as String),
      amount: _num(e['amount']),
    );
    return StaffLoan(
      id: json['id'] as String,
      loanNumber: json['loanNumber'] as String,
      kind: json['kind'] as String,
      frequency: json['frequency'] as String?,
      emiAmount: _num(json['emiAmount']),
      dueToday: _num(json['dueToday']),
      nextDue: json['nextDue'] == null ? null : emi(_map(json['nextDue'])),
      late: StaffLate.fromJson(_map(json['late'])),
      lateEmis: [
        for (final e in json['lateEmis'] as List<dynamic>? ?? const [])
          emi(e as Map<String, dynamic>),
      ],
      penaltyDue: _num(json['penaltyDue']),
      waiting: _num(json['waiting']),
      waitingPenalty: _num(json['waitingPenalty']),
      collectFrom: _day(json['collectFrom']),
    );
  }

  final String id;
  final String loanNumber;
  final String kind;
  final String? frequency;
  final double emiAmount;
  final double dueToday;
  final StaffEmi? nextDue;
  final StaffLate late;
  final List<StaffEmi> lateEmis;
  final double penaltyDue;

  /// Collected but not approved yet (not taken off the amounts above).
  final double waiting;

  /// The part of [waiting] that is penalty.
  final double waitingPenalty;

  static double _less(double due, double waiting) =>
      max(0, ((due - waiting) * 100).round()) / 100;

  /// What can be collected while something waits; the server refuses more, so
  /// the same EMI is not collected twice.
  double get emiStillDue => _less(dueNow, _waitingEmi);
  double get penaltyStillDue => _less(penaltyDue, waitingPenalty);

  double get _waitingEmi => _less(waiting, waitingPenalty);

  double get dueNow => late.amount + dueToday;

  /// Nothing waits: any amount, also an advance.
  bool get emiWaiting => _waitingEmi > 0;
  bool get emiCollected => emiWaiting && emiStillDue == 0;

  /// The earliest day a collection can have.
  final DateTime? collectFrom;

  /// "Weekly EMI"; null for a loan paid in one go (its amount is the next due).
  String? get emiLabel => kind != 'emi' || frequency == null
      ? null
      : '${frequency![0].toUpperCase()}${frequency!.substring(1)} EMI';

  @override
  List<Object?> get props => [
    id,
    loanNumber,
    kind,
    frequency,
    emiAmount,
    dueToday,
    nextDue,
    late,
    lateEmis,
    penaltyDue,
    waiting,
    waitingPenalty,
    collectFrom,
  ];
}

enum CollectionStatus {
  pending('Waiting for approval'),
  approved('Approved'),
  rejected('Rejected'),
  cancelled('Cancelled'),

  /// Approved, then the lender undid the payment.
  undone('Undone');

  const CollectionStatus(this.label);
  final String label;
}

/// Money an employee collected: waits for the lender, with its own receipt.
class StaffCollection extends Equatable {
  const StaffCollection({
    required this.id,
    required this.receiptNo,
    required this.status,
    required this.amount,
    required this.date,
    required this.mode,
    required this.purpose,
    this.employeeId,
    required this.employeeName,
    required this.borrowerName,
    required this.borrowerMobile,
    required this.loanNumber,
    required this.loanKind,
    required this.lenderName,
    this.lenderMobile,
    this.note,
    this.reason,
    this.createdAt,
    this.aboveDue = 0,
  });

  factory StaffCollection.fromJson(Map<String, dynamic> json) {
    final borrower = _map(json['borrower']);
    final loan = _map(json['loan']);
    final lender = _map(json['lender']);
    return StaffCollection(
      id: json['id'] as String,
      receiptNo: json['receiptNo'] as String,
      status: CollectionStatus.values.byName(json['status'] as String),
      amount: _num(json['amount']),
      date: DateTime.parse(json['date'] as String),
      mode: PaymentMode.fromJson(json['mode']) ?? PaymentMode.other,
      purpose: PaymentPurpose.fromJson(json['purpose']),
      note: json['note'] as String?,
      reason: json['reason'] as String?,
      createdAt: _day(json['createdAt'])?.toLocal(),
      employeeId: json['employeeId'] as String?,
      employeeName: json['employeeName'] as String,
      borrowerName: borrower['name'] as String,
      borrowerMobile: borrower['mobile'] as String,
      loanNumber: loan['loanNumber'] as String,
      loanKind: loan['kind'] as String,
      lenderName: lender['name'] as String,
      lenderMobile: lender['mobile'] as String?,
      aboveDue: _num(json['aboveDue']),
    );
  }

  final String id;
  final String receiptNo;
  final CollectionStatus status;
  final double amount;
  final DateTime date;
  final PaymentMode mode;
  final PaymentPurpose purpose;
  final String? note;

  /// Why the lender rejected it.
  final String? reason;
  final DateTime? createdAt;
  final String? employeeId;
  final String employeeName;
  final String borrowerName;
  final String borrowerMobile;
  final String loanNumber;
  final String loanKind;
  final String lenderName;
  final String? lenderMobile;

  /// For the lender, while it waits: how much is more than what is due now.
  final double aboveDue;

  @override
  List<Object?> get props => [
    id,
    receiptNo,
    status,
    amount,
    date,
    reason,
    aboveDue,
  ];
}
