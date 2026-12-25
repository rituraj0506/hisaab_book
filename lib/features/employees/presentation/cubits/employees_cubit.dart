import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/employee_model.dart';
import '../../domain/employees_repository.dart';

enum EmployeesStatus { loading, success, failure }

class EmployeesState extends Equatable {
  const EmployeesState({
    this.status = EmployeesStatus.loading,
    this.items = const [],
    this.unassigned = 0,
    this.errorMessage,
  });

  final EmployeesStatus status;
  final List<EmployeeModel> items;

  /// Borrowers with no employee.
  final int unassigned;
  final String? errorMessage;

  @override
  List<Object?> get props => [status, items, unassigned, errorMessage];
}

/// The lender's employees. The changes throw the server's error, for the form or
/// page that asked to show; the list is loaded again after each one.
class EmployeesCubit extends Cubit<EmployeesState> {
  EmployeesCubit(this._repository) : super(const EmployeesState());

  final EmployeesRepository _repository;

  Future<void> load() async {
    // A list already on screen stays there while it loads again.
    if (state.status != EmployeesStatus.success) emit(const EmployeesState());
    try {
      final list = await _repository.getEmployees();
      if (isClosed) return;
      emit(
        EmployeesState(
          status: EmployeesStatus.success,
          items: list.items,
          unassigned: list.unassigned,
        ),
      );
    } catch (e) {
      if (isClosed) return;
      emit(
        EmployeesState(
          status: EmployeesStatus.failure,
          errorMessage: e.toString(),
        ),
      );
    }
  }

  Future<EmployeeLogin> add(EmployeeFormData data) =>
      _thenLoad(_repository.addEmployee(data));

  Future<EmployeeModel> update(String id, EmployeeFormData data) =>
      _thenLoad(_repository.updateEmployee(id, data));

  Future<EmployeeModel> setActive(String id, {required bool active}) =>
      _thenLoad(_repository.setActive(id, active: active));

  Future<EmployeeLogin> resetPassword(String id) =>
      _thenLoad(_repository.resetPassword(id));

  Future<T> _thenLoad<T>(Future<T> change) async {
    final result = await change;
    if (!isClosed) load(); // not awaited: the answer shows at once
    return result;
  }
}
