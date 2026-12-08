import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/models/borrower_model.dart';
import '../../domain/borrowers_repository.dart';

part 'borrower_profile_state.dart';

/// One borrower's profile: shows the list copy at once, then loads the full
/// record (history, total loans) and handles delete.
class BorrowerProfileCubit extends Cubit<BorrowerProfileState> {
  BorrowerProfileCubit(this._repository, BorrowerModel initial)
    : super(BorrowerProfileState(borrower: initial));

  final BorrowersRepository _repository;

  Future<void> load() async {
    emit(state.copyWith(loading: true, clearError: true));
    try {
      final b = await _repository.getBorrower(state.borrower.id);
      emit(state.copyWith(borrower: b, loading: false, loaded: true));
    } catch (e) {
      emit(
        state.copyWith(
          loading: false,
          errorMessage: e.toString(),
          gone: e is ApiException && e.statusCode == 404,
        ),
      );
    }
  }

  /// After the Edit page saved changes.
  void edited(BorrowerModel b) => emit(state.copyWith(borrower: b));

  Future<void> delete() async {
    if (state.deleting) return;
    emit(state.copyWith(deleting: true, clearError: true));
    try {
      final result = await _repository.deleteBorrower(state.borrower.id);
      emit(state.copyWith(deleting: false, deleteResult: result));
    } catch (e) {
      emit(state.copyWith(deleting: false, errorMessage: e.toString()));
    }
  }
}
