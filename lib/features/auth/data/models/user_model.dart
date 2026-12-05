import 'package:equatable/equatable.dart';

class UserModel extends Equatable {
  const UserModel({
    required this.id,
    required this.name,
    required this.mobile,
    this.businessName,
  });

  final String id;
  final String name;
  final String mobile;
  final String? businessName;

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
  );

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'mobile': mobile,
    'businessName': businessName,
  };

  @override
  List<Object?> get props => [id, name, mobile, businessName];
}
