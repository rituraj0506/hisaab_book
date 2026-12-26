import '../data/models/employee_model.dart';
import '../data/models/late_borrower_model.dart';

/// Every employee, and how many borrowers nobody collects from.
typedef EmployeeList = ({List<EmployeeModel> items, int unassigned});

/// The lender's employees and their logins.
abstract class EmployeesRepository {
  Future<EmployeeList> getEmployees();

  /// Gives the borrowers, with all their loans, to [employeeId] (null = nobody).
  /// One who is with another employee is moved.
  Future<void> assignBorrowers(
    List<String> borrowerIds, {
    required String? employeeId,
  });

  /// Late borrowers by days late: 1–30, 31–60 … 180+ (also the empty ones).
  Future<List<LateSection>> getLateSections();

  /// Adds an employee; the answer holds the temporary password (shown once).
  Future<EmployeeLogin> addEmployee(EmployeeFormData data);

  Future<EmployeeModel> updateEmployee(String id, EmployeeFormData data);

  /// Turns the login on or off. Off logs the employee out at once.
  Future<EmployeeModel> setActive(String id, {required bool active});

  /// A new temporary password; the employee is logged out everywhere.
  Future<EmployeeLogin> resetPassword(String id);
}
