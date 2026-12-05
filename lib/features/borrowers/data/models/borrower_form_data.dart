import 'package:equatable/equatable.dart';

import 'borrower_model.dart';

/// What the Add / Edit Borrower form holds, cleaned up:
/// trimmed text, Aadhaar as 12 digits, PAN in capitals, blanks as null.
class BorrowerFormData extends Equatable {
  BorrowerFormData({
    required String name,
    required String mobile,
    String? aadhaar,
    String? pan,
    this.address = const BorrowerAddress(),
  }) : name = name.trim(),
       mobile = mobile.trim(),
       aadhaar = _blankToNull(aadhaar?.replaceAll(RegExp(r'\s'), '')),
       pan = _blankToNull(pan?.trim().toUpperCase());

  /// The form pre-filled from an existing borrower (Edit).
  factory BorrowerFormData.fromBorrower(BorrowerModel b) => BorrowerFormData(
    name: b.name,
    mobile: b.mobile,
    aadhaar: b.aadhaar,
    pan: b.pan,
    address: b.address,
  );

  final String name;
  final String mobile;
  final String? aadhaar;
  final String? pan;
  final BorrowerAddress address;

  static String? _blankToNull(String? v) => (v == null || v.isEmpty) ? null : v;

  /// Body for POST /borrowers: only filled fields.
  Map<String, dynamic> toCreateJson() => {
    'name': name,
    'mobile': mobile,
    'aadhaar': ?aadhaar,
    'pan': ?pan,
    if (!address.isEmpty) 'address': address.toJson(),
  };

  /// Body for PATCH: only fields that differ from [original].
  /// A cleared optional field is sent as null, which removes it.
  Map<String, dynamic> changesFrom(BorrowerModel original) {
    final before = BorrowerFormData.fromBorrower(original);
    final beforeAddress = before.address.toJson();
    final afterAddress = address.toJson();
    return {
      if (name != before.name) 'name': name,
      if (mobile != before.mobile) 'mobile': mobile,
      if (aadhaar != before.aadhaar) 'aadhaar': aadhaar,
      if (pan != before.pan) 'pan': pan,
      if (!_sameMap(beforeAddress, afterAddress))
        'address': afterAddress.isEmpty ? null : afterAddress,
    };
  }

  /// Aadhaar or PAN differs from [original] (needs extra care during a loan).
  bool changesKyc(BorrowerModel original) {
    final c = changesFrom(original);
    return c.containsKey('aadhaar') || c.containsKey('pan');
  }

  static bool _sameMap(Map<String, dynamic> a, Map<String, dynamic> b) =>
      a.length == b.length && a.entries.every((e) => b[e.key] == e.value);

  @override
  List<Object?> get props => [name, mobile, aadhaar, pan, address];
}
