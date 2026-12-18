import 'package:equatable/equatable.dart';

/// What a loan is for (client requirement, 11 Dec 2026). Same keys as the server.
enum LoanPurpose {
  eRickshaw('e_rickshaw', 'E-rickshaw', vehicle: true),
  battery('battery', 'Battery'),
  twoWheeler('two_wheeler', 'Two-wheeler', vehicle: true),
  selfFinance('self_finance', 'Self finance'),
  business('business', 'Business'),
  mobile('mobile', 'Mobile / electronics'),
  other('other', 'Other');

  const LoanPurpose(this.api, this.label, {this.vehicle = false});

  final String api;
  final String label;

  /// A vehicle loan: without a vehicle number it is "number pending".
  final bool vehicle;

  static LoanPurpose? fromJson(Object? v) {
    for (final p in values) {
      if (p.api == v) return p;
    }
    return null;
  }
}

/// "up 32-ab 1234" → "UP32AB1234": what search compares (same as the server).
String cleanNumber(String? text) =>
    (text ?? '').toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

/// Vehicle / chassis number and a few details of what the loan paid for.
class LoanAsset extends Equatable {
  const LoanAsset({this.vehicleNumber, this.chassisNumber, this.details});

  static LoanAsset? fromJson(Object? v) {
    if (v is! Map<String, dynamic>) return null;
    final a = LoanAsset(
      vehicleNumber: v['vehicleNumber'] as String?,
      chassisNumber: v['chassisNumber'] as String?,
      details: v['details'] as String?,
    );
    return a.isEmpty ? null : a;
  }

  final String? vehicleNumber;
  final String? chassisNumber;
  final String? details;

  bool get isEmpty =>
      (vehicleNumber ?? '').isEmpty &&
      (chassisNumber ?? '').isEmpty &&
      (details ?? '').isEmpty;

  @override
  List<Object?> get props => [vehicleNumber, chassisNumber, details];
}

/// The lender's own business, shown when a loan is not assigned to a dealer.
const kOwnBusiness = 'AK Finance';

/// "Sharma Motors", or [kOwnBusiness] for the lender's own loan.
String assignedToLabelOf(String? dealer) =>
    (dealer ?? '').trim().isEmpty ? kOwnBusiness : dealer!.trim();

/// One change to purpose / numbers after the loan was saved.
class AssetChange extends Equatable {
  const AssetChange({required this.field, this.from, this.to});

  factory AssetChange.fromJson(Map<String, dynamic> j) => AssetChange(
    field: j['field'] as String? ?? '',
    from: j['from'] as String?,
    to: j['to'] as String?,
  );

  final String field;
  final String? from;
  final String? to;

  /// "Vehicle number", "Purpose" …
  String get label => switch (field) {
    'purpose' => 'Purpose',
    'purposeOther' => 'Purpose (other)',
    'assignedTo' => 'Assigned to',
    // A correction of the loan (owner, 18 Dec 2026).
    'loanNumber' => 'Loan number',
    'principal' => 'Loan amount',
    'givenOn' => 'Loan date',
    'interest' => 'Interest',
    'emis' => 'EMIs',
    'firstDueOn' => 'First EMI',
    'lastDueOn' => 'Last EMI',
    'firstDueGraceDays' => 'Grace period',
    'charges' => 'Charges',
    'payout' => 'Given in hand',
    'penalty' => 'Penalty',
    'note' => 'Note',
    'vehicleNumber' => 'Vehicle number',
    'chassisNumber' => 'Chassis number',
    'details' => 'Details',
    _ => field,
  };

  /// A value as shown: purpose keys become their names; empty is "—".
  String show(String? v) {
    if (field == 'assignedTo') return assignedToLabelOf(v);
    if (v == null || v.isEmpty) return '—';
    if (field == 'purpose') return LoanPurpose.fromJson(v)?.label ?? v;
    return v;
  }

  @override
  List<Object?> get props => [field, from, to];
}

class AssetHistoryEntry extends Equatable {
  const AssetHistoryEntry({required this.at, required this.changes});

  factory AssetHistoryEntry.fromJson(Map<String, dynamic> j) =>
      AssetHistoryEntry(
        at:
            DateTime.tryParse(j['at'] as String? ?? '')?.toLocal() ??
            DateTime.now(),
        changes: [
          for (final c in (j['changes'] as List? ?? const []))
            AssetChange.fromJson(c as Map<String, dynamic>),
        ],
      );

  final DateTime at;
  final List<AssetChange> changes;

  @override
  List<Object?> get props => [at, changes];
}

/// A server warning that does not stop saving, e.g. the same vehicle number
/// on another open loan (owner, 11 Dec 2026: warn, do not block).
class LoanWarning extends Equatable {
  const LoanWarning({required this.code, required this.message, this.loanId});

  factory LoanWarning.fromJson(Map<String, dynamic> j) => LoanWarning(
    code: j['code'] as String? ?? '',
    message: j['message'] as String? ?? '',
    loanId: j['loanId'] as String?,
  );

  static List<LoanWarning> listFrom(Object? v) => [
    for (final w in (v is List ? v : const []))
      if (w is Map<String, dynamic>) LoanWarning.fromJson(w),
  ];

  final String code;
  final String message;
  final String? loanId;

  @override
  List<Object?> get props => [code, message, loanId];
}
