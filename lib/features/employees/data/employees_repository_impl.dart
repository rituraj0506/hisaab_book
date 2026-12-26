import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../domain/employees_repository.dart';
import 'models/employee_model.dart';
import 'models/late_borrower_model.dart';

/// Talks to the backend's /employees API.
class EmployeesRepositoryImpl implements EmployeesRepository {
  EmployeesRepositoryImpl(this._client);

  final DioClient _client;

  static Map<String, dynamic> _data(Map<String, dynamic> body) =>
      body['data'] as Map<String, dynamic>;

  static EmployeeModel _employee(Map<String, dynamic> body) =>
      EmployeeModel.fromJson(_data(body)['employee'] as Map<String, dynamic>);

  static EmployeeLogin _login(Map<String, dynamic> body) => EmployeeLogin(
    employee: _employee(body),
    password: _data(body)['password'] as String,
  );

  @override
  Future<EmployeeList> getEmployees() async {
    final body = await _client.get<Map<String, dynamic>>(ApiEndPoint.employees);
    final data = _data(body);
    return (
      items: [
        for (final e in data['items'] as List<dynamic>)
          EmployeeModel.fromJson(e as Map<String, dynamic>),
      ],
      unassigned: (data['unassigned'] as num?)?.toInt() ?? 0,
    );
  }

  /// The server takes at most this many in one call.
  static const _assignAtOnce = 500;

  @override
  Future<void> assignBorrowers(
    List<String> borrowerIds, {
    required String? employeeId,
  }) async {
    // If a later part fails, assigning the same borrowers again is harmless.
    for (var i = 0; i < borrowerIds.length; i += _assignAtOnce) {
      await _client.post<dynamic>(
        ApiEndPoint.employeesAssign,
        data: {
          'borrowerIds': borrowerIds.skip(i).take(_assignAtOnce).toList(),
          'employeeId': employeeId,
        },
      );
    }
  }

  @override
  Future<List<LateSection>> getLateSections() async => LateSection.listFromJson(
    _data(await _client.get(ApiEndPoint.employeesLate)),
  );

  @override
  Future<EmployeeLogin> addEmployee(EmployeeFormData data) async => _login(
    await _client.post(ApiEndPoint.employees, data: data.toCreateJson()),
  );

  @override
  Future<EmployeeModel> updateEmployee(
    String id,
    EmployeeFormData data,
  ) async => _employee(
    await _client.patch(ApiEndPoint.employee(id), data: data.toUpdateJson()),
  );

  @override
  Future<EmployeeModel> setActive(String id, {required bool active}) async =>
      _employee(
        await _client.post(
          active
              ? ApiEndPoint.employeeEnable(id)
              : ApiEndPoint.employeeDisable(id),
        ),
      );

  @override
  Future<EmployeeLogin> resetPassword(String id) async =>
      _login(await _client.post(ApiEndPoint.employeeResetPassword(id)));
}
