import 'package:equatable/equatable.dart';

/// What the lender can switch on or off for an employee.
enum EmployeePermission {
  overview('Overview', 'Totals of their own borrowers on their home'),
  collectPayment('Collect payment', 'Collect money and give a receipt'),
  overdue('Overdue', 'Late EMIs of their own borrowers'),
  addBorrower('Add borrower', 'Add a new borrower (never a loan)'),
  downloadReports(
    'Download reports',
    'Expected, overdue and penalty of their own borrowers',
  );

  const EmployeePermission(this.label, this.hint);

  final String label;
  final String hint;

  /// What a new employee starts with (the same as the server).
  static const starting = {overview, collectPayment, overdue};
}

/// A person who works for the lender and has their own login.
class EmployeeModel extends Equatable {
  const EmployeeModel({
    required this.id,
    required this.name,
    required this.mobile,
    this.designation,
    this.address,
    this.joinedOn,
    this.active = true,
    this.mustChangePassword = false,
    this.lastLoginAt,
    this.permissions = EmployeePermission.starting,
    this.borrowers = 0,
  });

  final String id;
  final String name;

  /// Also the login id.
  final String mobile;
  final String? designation;
  final String? address;
  final DateTime? joinedOn;

  /// False: the login is turned off.
  final bool active;

  /// Still on the temporary password (first login not finished).
  final bool mustChangePassword;
  final DateTime? lastLoginAt;

  /// Features switched on.
  final Set<EmployeePermission> permissions;

  /// How many borrowers they collect from.
  final int borrowers;

  factory EmployeeModel.fromJson(Map<String, dynamic> json) {
    DateTime? date(String key) =>
        json[key] == null ? null : DateTime.parse(json[key] as String);
    final switches = json['permissions'] as Map<String, dynamic>?;
    return EmployeeModel(
      id: json['id'] as String,
      name: json['name'] as String,
      mobile: json['mobile'] as String,
      designation: json['designation'] as String?,
      address: json['address'] as String?,
      joinedOn: date('joinedOn'),
      active: json['active'] as bool? ?? true,
      mustChangePassword: json['mustChangePassword'] as bool? ?? false,
      lastLoginAt: date('lastLoginAt')?.toLocal(),
      permissions: switches == null
          ? EmployeePermission.starting
          : {
              for (final p in EmployeePermission.values)
                if (switches[p.name] == true) p,
            },
      borrowers: (json['borrowers'] as num?)?.toInt() ?? 0,
    );
  }

  @override
  List<Object?> get props => [
    id,
    name,
    mobile,
    designation,
    address,
    joinedOn,
    active,
    mustChangePassword,
    lastLoginAt,
    permissions,
    borrowers,
  ];
}

/// What the lender types in the add / edit form.
class EmployeeFormData {
  const EmployeeFormData({
    required this.name,
    required this.mobile,
    this.designation = '',
    this.address = '',
    this.joinedOn,
    this.permissions = EmployeePermission.starting,
  });

  final Set<EmployeePermission> permissions;
  final String name;
  final String mobile;
  final String designation;
  final String address;
  final DateTime? joinedOn;

  Map<String, bool> get _switches => {
    for (final p in EmployeePermission.values) p.name: permissions.contains(p),
  };

  String? get _joined => joinedOn?.toIso8601String().substring(0, 10);

  /// New employee: blank fields are left out.
  Map<String, dynamic> toCreateJson() => {
    'name': name.trim(),
    'mobile': mobile.trim(),
    if (designation.trim().isNotEmpty) 'designation': designation.trim(),
    if (address.trim().isNotEmpty) 'address': address.trim(),
    'joinedOn': ?_joined,
    'permissions': _switches,
  };

  /// Edit: every field; null clears it.
  Map<String, dynamic> toUpdateJson() => {
    'name': name.trim(),
    'mobile': mobile.trim(),
    'designation': designation.trim().isEmpty ? null : designation.trim(),
    'address': address.trim().isEmpty ? null : address.trim(),
    'joinedOn': _joined,
    'permissions': _switches,
  };
}

/// An employee with the temporary password just made. The server shows it only once.
class EmployeeLogin {
  const EmployeeLogin({required this.employee, required this.password});

  final EmployeeModel employee;
  final String password;

  /// The WhatsApp / SMS message for the employee.
  String toText() =>
      'Hello ${employee.name},\n'
      'Your AK Finance login is ready.\n\n'
      'Mobile: ${employee.mobile}\n'
      'Temporary password: $password\n\n'
      'Open the AK Finance app and log in. You will set your own password '
      'first. Do not share it with anyone.';
}
