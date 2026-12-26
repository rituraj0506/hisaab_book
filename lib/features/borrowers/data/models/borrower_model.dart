import 'package:equatable/equatable.dart';

/// Badge on the borrower card. [noLoan] = added but no loan given yet.
enum BorrowerStatus { active, byajDue, overdue, closed, noLoan }

class BorrowerAddress extends Equatable {
  const BorrowerAddress({
    this.line,
    this.landmark,
    this.city,
    this.district,
    this.state,
    this.pincode,
  });

  final String? line;
  final String? landmark;
  final String? city;
  final String? district;
  final String? state;
  final String? pincode;

  bool get isEmpty => toJson().isEmpty;

  /// "House 12, Main Road, Rampur" style one-liner for cards.
  String get short => [line, city].whereType<String>().join(', ');

  factory BorrowerAddress.fromJson(Map<String, dynamic> json) =>
      BorrowerAddress(
        line: json['line'] as String?,
        landmark: json['landmark'] as String?,
        city: json['city'] as String?,
        district: json['district'] as String?,
        state: json['state'] as String?,
        pincode: json['pincode'] as String?,
      );

  /// Only filled fields are sent, so the backend never stores empty strings.
  Map<String, dynamic> toJson() => {
    for (final e in {
      'line': line,
      'landmark': landmark,
      'city': city,
      'district': district,
      'state': state,
      'pincode': pincode,
    }.entries)
      if (e.value != null && e.value!.trim().isNotEmpty) e.key: e.value!.trim(),
  };

  @override
  List<Object?> get props => [line, landmark, city, district, state, pincode];
}

/// One changed field in the edit history. Aadhaar / PAN come masked.
class BorrowerChange extends Equatable {
  const BorrowerChange({required this.field, this.from, this.to});

  final String field;
  final String? from;
  final String? to;

  /// "address.city" -> "City"
  String get label => switch (field) {
    'name' => 'Name',
    'mobile' => 'Mobile',
    'aadhaar' => 'Aadhaar',
    'pan' => 'PAN',
    'notes' => 'Notes',
    'address.line' => 'Address',
    'address.landmark' => 'Landmark',
    'address.city' => 'City / village',
    'address.district' => 'District',
    'address.state' => 'State',
    'address.pincode' => 'Pincode',
    'collector' => 'Collected by',
    _ => field,
  };

  factory BorrowerChange.fromJson(Map<String, dynamic> json) => BorrowerChange(
    field: json['field'] as String,
    from: json['from'] as String?,
    to: json['to'] as String?,
  );

  @override
  List<Object?> get props => [field, from, to];
}

enum BorrowerHistoryAction { updated, deleted, restored }

/// Something that happened to the borrower: edited, deleted or restored.
class BorrowerHistoryEntry extends Equatable {
  const BorrowerHistoryEntry({
    required this.at,
    required this.action,
    this.changes = const [],
  });

  final DateTime at;
  final BorrowerHistoryAction action;
  final List<BorrowerChange> changes;

  factory BorrowerHistoryEntry.fromJson(Map<String, dynamic> json) =>
      BorrowerHistoryEntry(
        at: DateTime.parse(json['at'] as String).toLocal(),
        action: switch (json['action']) {
          'deleted' => BorrowerHistoryAction.deleted,
          'restored' => BorrowerHistoryAction.restored,
          _ => BorrowerHistoryAction.updated,
        },
        changes: [
          for (final c in (json['changes'] as List<dynamic>? ?? const []))
            BorrowerChange.fromJson(c as Map<String, dynamic>),
        ],
      );

  @override
  List<Object?> get props => [at, action, changes];
}

/// An employee on a borrower: who collects from them, or who added them.
class BorrowerCollector extends Equatable {
  const BorrowerCollector({
    required this.id,
    required this.name,
    this.active = true,
  });

  final String id;
  final String name;

  /// False: their login is turned off, so nobody is really collecting.
  final bool active;

  factory BorrowerCollector.fromJson(Map<String, dynamic> json) =>
      BorrowerCollector(
        id: json['id'] as String,
        name: json['name'] as String,
        active: json['active'] as bool? ?? true,
      );

  @override
  List<Object?> get props => [id, name, active];
}

class BorrowerModel extends Equatable {
  const BorrowerModel({
    required this.id,
    required this.name,
    required this.mobile,
    this.aadhaar,
    this.pan,
    this.address = const BorrowerAddress(),
    this.loanCount = 0,
    this.outstanding = 0,
    this.status = BorrowerStatus.noLoan,
    this.createdAt,
    this.deletedAt,
    this.pastLoans = 0,
    this.history = const [],
    this.vehicleNumbers = const [],
    this.collector,
    this.addedBy,
  });

  /// The employee who collects from them; null = nobody yet.
  final BorrowerCollector? collector;

  /// The employee who added them; null = the lender did.
  final BorrowerCollector? addedBy;

  /// Vehicle / chassis numbers on their loans (list only), to search by them.
  final List<String> vehicleNumbers;

  /// True when [query] matches one of [vehicleNumbers] (any spacing / case).
  bool matchesNumber(String query) {
    final q = query.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');
    if (q.length < 2) return false;
    return vehicleNumbers.any(
      (n) => n.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '').contains(q),
    );
  }

  /// The search box: name, mobile, village, or a vehicle / chassis number.
  bool matches(String query) {
    final q = query.trim().toLowerCase();
    return q.isEmpty ||
        name.toLowerCase().contains(q) ||
        mobile.contains(q) ||
        village.toLowerCase().contains(q) ||
        matchesNumber(q);
  }

  final String id;
  final String name;
  final String mobile;
  final String? aadhaar;
  final String? pan;
  final BorrowerAddress address;

  /// Active loans and what they owe today (rupees), from the backend summary.
  final int loanCount;
  final double outstanding;
  final BorrowerStatus status;

  final DateTime? createdAt;

  /// Set for deleted (archived) borrowers.
  final DateTime? deletedAt;

  /// Loans of any status; only sent in the deleted borrowers list.
  final int pastLoans;

  /// Newest first; only sent when one borrower is fetched.
  final List<BorrowerHistoryEntry> history;

  bool get hasActiveLoans => loanCount > 0;

  /// Place shown under the name: city/village, else the address line.
  String get village => address.city ?? address.line ?? '';

  /// Aadhaar shown on screen: only the last 4 digits.
  String? get maskedAadhaar => aadhaar == null || aadhaar!.length < 4
      ? null
      : 'XXXX XXXX ${aadhaar!.substring(aadhaar!.length - 4)}';

  /// PAN shown on screen: ABXXXXX34F style.
  String? get maskedPan => pan == null || pan!.length != 10
      ? pan
      : '${pan!.substring(0, 2)}XXXXX${pan!.substring(7)}';

  /// Reads the backend borrower:
  /// {id, name, mobile, aadhaar, pan, address{...}, loans{activeCount, totalOutstanding},
  ///  createdAt, deletedAt, pastLoans?, history?}
  factory BorrowerModel.fromJson(Map<String, dynamic> json) {
    final loans = json['loans'] as Map<String, dynamic>?;
    final activeCount = (loans?['activeCount'] as num?)?.toInt() ?? 0;
    final address = json['address'];
    DateTime? date(Object? v) =>
        v is String ? DateTime.tryParse(v)?.toLocal() : null;
    return BorrowerModel(
      id: json['id'].toString(),
      name: json['name'] as String,
      mobile: json['mobile'] as String? ?? '',
      aadhaar: json['aadhaar'] as String?,
      pan: json['pan'] as String?,
      address: address is Map<String, dynamic>
          ? BorrowerAddress.fromJson(address)
          : const BorrowerAddress(),
      loanCount: activeCount,
      outstanding: (loans?['totalOutstanding'] as num? ?? 0).toDouble(),
      status: activeCount > 0 ? BorrowerStatus.active : BorrowerStatus.noLoan,
      createdAt: date(json['createdAt']),
      deletedAt: date(json['deletedAt']),
      pastLoans: (json['pastLoans'] as num?)?.toInt() ?? 0,
      history: [
        for (final h in (json['history'] as List<dynamic>? ?? const []))
          BorrowerHistoryEntry.fromJson(h as Map<String, dynamic>),
      ],
      vehicleNumbers: [
        for (final n in (json['vehicleNumbers'] as List<dynamic>? ?? const []))
          if (n is String) n,
      ],
      collector: json['collector'] is Map<String, dynamic>
          ? BorrowerCollector.fromJson(
              json['collector'] as Map<String, dynamic>,
            )
          : null,
      addedBy: json['addedBy'] is Map<String, dynamic>
          ? BorrowerCollector.fromJson(json['addedBy'] as Map<String, dynamic>)
          : null,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    mobile,
    aadhaar,
    pan,
    address,
    loanCount,
    outstanding,
    status,
    createdAt,
    deletedAt,
    pastLoans,
    history,
    vehicleNumbers,
    collector,
    addedBy,
  ];
}
