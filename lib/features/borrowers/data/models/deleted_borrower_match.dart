/// Thrown when a new borrower looks like someone deleted earlier
/// (server 409 BORROWER_DELETED). The app offers Restore instead.
class DeletedBorrowerMatch implements Exception {
  const DeletedBorrowerMatch({
    required this.message,
    required this.borrowerId,
    required this.name,
    required this.mobile,
    required this.matchedBy,
    required this.canAddAsNew,
    this.maskedAadhaar,
    this.deletedAt,
    this.pastLoans = 0,
  });

  final String message;
  final String borrowerId;
  final String name;
  final String mobile;

  /// "aadhaar", "pan" or "mobile".
  final String matchedBy;

  /// Only a mobile match may be a different person.
  final bool canAddAsNew;
  final String? maskedAadhaar;
  final DateTime? deletedAt;
  final int pastLoans;

  static const code = 'BORROWER_DELETED';

  factory DeletedBorrowerMatch.fromJson(
    String message,
    Map<String, dynamic> data,
  ) {
    final b = data['borrower'] as Map<String, dynamic>;
    final deletedAt = b['deletedAt'];
    return DeletedBorrowerMatch(
      message: message,
      borrowerId: b['id'].toString(),
      name: b['name'] as String,
      mobile: b['mobile'] as String? ?? '',
      matchedBy: data['matchedBy'] as String? ?? 'mobile',
      canAddAsNew: data['canAddAsNew'] as bool? ?? false,
      maskedAadhaar: b['aadhaar'] as String?,
      deletedAt: deletedAt is String
          ? DateTime.tryParse(deletedAt)?.toLocal()
          : null,
      pastLoans: (b['pastLoans'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  String toString() => message;
}
