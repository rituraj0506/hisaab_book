import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/borrower_model.dart';
import '../../domain/borrowers_repository.dart';

part 'deleted_borrowers_state.dart';

/// "Deleted borrowers" screen: list them and restore one.
class DeletedBorrowersCubit extends Cubit<DeletedBorrowersState> {
  DeletedBorrowersCubit(this._repository)
    : super(const DeletedBorrowersState());

  final BorrowersRepository _repository;

  Future<void> load() async {
    emit(state.copyWith(status: DeletedBorrowersStatus.loading));
    try {
      final list = await _repository.getDeletedBorrowers();
      emit(state.copyWith(status: DeletedBorrowersStatus.success, items: list));
    } catch (e) {
      emit(
        state.copyWith(
          status: DeletedBorrowersStatus.failure,
          errorMessage: e.toString(),
        ),
      );
    }
  }

  /// Returns the restored borrower, or null if it failed (message in state).
  Future<BorrowerModel?> restore(String id) async {
    if (state.restoringIds.contains(id)) return null;
    emit(state.copyWith(restoringIds: {...state.restoringIds, id}));
    try {
      final b = await _repository.restoreBorrower(id);
      emit(
        state.copyWith(
          items: state.items.where((x) => x.id != id).toList(),
          restoringIds: {...state.restoringIds}..remove(id),
          restored: [...state.restored, b],
        ),
      );
      return b;
    } catch (e) {
      emit(
        state.copyWith(
          restoringIds: {...state.restoringIds}..remove(id),
          errorMessage: e.toString(),
        ),
      );
      return null;
    }
  }
}
