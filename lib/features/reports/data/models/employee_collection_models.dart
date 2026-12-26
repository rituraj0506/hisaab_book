import 'package:equatable/equatable.dart';

import '../../../payments/data/models/payment_models.dart' show PaymentPurpose;
import '../../../staff/data/models/staff_models.dart' show StaffTotal;

/// What one person collected in the chosen dates.
class PersonCollections extends Equatable {
  const PersonCollections({
    this.id,
    this.name,
    this.active = true,
    this.received = const StaffTotal(),
    this.byMode = const {},
    this.waiting = const StaffTotal(),
    this.rejected = const StaffTotal(),
  });

  factory PersonCollections.fromJson(Map<String, dynamic> j) {
    StaffTotal total(String key) =>
        StaffTotal.fromJson(j[key] as Map<String, dynamic>? ?? const {});
    return PersonCollections(
      id: j['id'] as String?,
      name: j['name'] as String?,
      active: j['active'] != false,
      received: total('received'),
      byMode: {
        for (final e
            in (j['byMode'] as Map<String, dynamic>? ?? const {}).entries)
          e.key: (e.value as num).toDouble(),
      },
      waiting: total('waiting'),
      rejected: total('rejected'),
    );
  }

  /// Null: the lender's own payments (also in the totals of everybody).
  final String? id;
  final String? name;

  /// False: the employee's login is turned off.
  final bool active;

  /// Saved on loans; undone payments are left out.
  final StaffTotal received;

  /// The received money by cash, upi, bank, other.
  final Map<String, double> byMode;

  /// Waiting for the lender's approval.
  final StaffTotal waiting;
  final StaffTotal rejected;

  @override
  List<Object?> get props => [
    id,
    name,
    active,
    received,
    byMode,
    waiting,
    rejected,
  ];
}

enum CollectedStatus {
  received('Received'),
  waiting('Waiting for approval'),
  rejected('Rejected');

  const CollectedStatus(this.label);
  final String label;
}

/// One payment, or a collection that is not on a loan (yet).
class CollectedRow extends Equatable {
  const CollectedRow({
    required this.id,
    required this.status,
    required this.date,
    required this.amount,
    required this.mode,
    required this.purpose,
    this.receiptNo,
    this.reason,
    this.employeeId,
    this.employeeName,
    required this.borrower,
    required this.mobile,
    required this.loanNumber,
  });

  factory CollectedRow.fromJson(Map<String, dynamic> j) => CollectedRow(
    id: j['id'] as String,
    status: CollectedStatus.values.byName(j['status'] as String),
    date: DateTime.parse(j['date'] as String),
    amount: (j['amount'] as num).toDouble(),
    mode: j['mode'] as String? ?? 'cash',
    purpose: PaymentPurpose.fromJson(j['purpose']),
    receiptNo: j['receiptNo'] as String?,
    reason: j['reason'] as String?,
    employeeId: j['employeeId'] as String?,
    employeeName: j['employeeName'] as String?,
    borrower: j['borrower'] as String? ?? '',
    mobile: j['mobile'] as String? ?? '',
    loanNumber: j['loanNumber'] as String? ?? '',
  );

  final String id;
  final CollectedStatus status;
  final DateTime date;
  final double amount;
  final String mode;
  final PaymentPurpose purpose;
  final String? receiptNo;

  /// Why it was rejected.
  final String? reason;

  /// Null: the lender took it.
  final String? employeeId;
  final String? employeeName;
  final String borrower;
  final String mobile;
  final String loanNumber;

  String get purposeLabel => switch (purpose) {
    PaymentPurpose.kisht => 'EMI',
    PaymentPurpose.penalty => 'Penalty',
    PaymentPurpose.settle => 'Settlement',
  };

  @override
  List<Object?> get props => [id, status, date, amount, reason];
}

/// Who collected how much from [from] to [to], by the day of collection.
class EmployeeCollections extends Equatable {
  const EmployeeCollections({
    required this.from,
    required this.to,
    required this.people,
    required this.totals,
    this.rows = const [],
  });

  factory EmployeeCollections.fromJson(Map<String, dynamic> j) =>
      EmployeeCollections(
        from: DateTime.parse(j['from'] as String),
        to: DateTime.parse(j['to'] as String),
        people: [
          for (final p in j['people'] as List<dynamic>)
            PersonCollections.fromJson(p as Map<String, dynamic>),
        ],
        totals: PersonCollections.fromJson(j['totals'] as Map<String, dynamic>),
        rows: [
          for (final r in j['rows'] as List<dynamic>? ?? const [])
            CollectedRow.fromJson(r as Map<String, dynamic>),
        ],
      );

  /// Asks for the lender's own payments, and for everybody's.
  static const self = 'self';
  static const all = 'all';

  final DateTime from;
  final DateTime to;

  /// Most collected first; the lender last.
  final List<PersonCollections> people;
  final PersonCollections totals;

  /// Oldest first; only when asked for a person or for all.
  final List<CollectedRow> rows;

  @override
  List<Object?> get props => [from, to, people, totals, rows];
}
