import 'package:equatable/equatable.dart';

class UserModel extends Equatable {
  const UserModel({
    required this.id,
    required this.name,
    required this.mobile,
    this.businessName,
    this.role = 'owner',
    this.designation,
    this.mustChangePassword = false,
  });

  final String id;
  final String name;
  final String mobile;
  final String? businessName;

  /// "owner" (the lender) or "employee".
  final String role;

  /// Employees only, e.g. "Collection agent".
  final String? designation;

  /// An employee still on the temporary password from the lender.
  final bool mustChangePassword;

  bool get isEmployee => role == 'employee';

  /// Name shown in greetings: business name if set, else the person's name.
  String get displayName =>
      (businessName == null || businessName!.trim().isEmpty)
      ? name
      : businessName!;

  /// Reads the backend's camelCase user. `business_name` is still accepted
  /// so a user saved by an older app version loads without errors.
  factory UserModel.fromJson(Map<String, dynamic> json) => UserModel(
    id: json['id'].toString(),
    name: json['name'] as String,
    mobile: json['mobile'] as String,
    businessName: (json['businessName'] ?? json['business_name']) as String?,
    // Not there in a user saved by an older app version: a lender.
    role: json['role'] as String? ?? 'owner',
    designation: json['designation'] as String?,
    mustChangePassword: json['mustChangePassword'] as bool? ?? false,
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'mobile': mobile,
    'businessName': businessName,
    'role': role,
    'designation': designation,
    'mustChangePassword': mustChangePassword,
  };

  @override
  List<Object?> get props => [
    id,
    name,
    mobile,
    businessName,
    role,
    designation,
    mustChangePassword,
  ];
}
