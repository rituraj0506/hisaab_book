import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../data/models/borrower_model.dart';
import '../../domain/borrowers_repository.dart';

part 'borrowers_state.dart';

class BorrowersCubit extends Cubit<BorrowersState> {
  BorrowersCubit(this._repository) : super(const BorrowersState());

  final BorrowersRepository _repository;

  Future<void> load() async {
    emit(state.copyWith(status: BorrowersStatus.loading));
    try {
      final list = await _repository.getBorrowers();
      emit(state.copyWith(status: BorrowersStatus.success, all: list));
    } catch (e) {
      emit(
        state.copyWith(
          status: BorrowersStatus.failure,
          errorMessage: e.toString(),
        ),
      );
    }
  }

  /// Fresh numbers without a loading screen: the list stays while it loads,
  /// and a failure keeps the list (pull down shows the error). If the list
  /// never loaded, this is a normal [load].
  Future<void> refresh() async {
    if (state.status != BorrowersStatus.success) return load();
    try {
      final list = await _repository.getBorrowers();
      emit(state.copyWith(status: BorrowersStatus.success, all: list));
    } catch (_) {
      // Keep what is on screen.
    }
  }

  void search(String query) => emit(state.copyWith(query: query));

  /// Puts a new or restored borrower at the top of the list.
  void added(BorrowerModel borrower) => emit(
    state.copyWith(
      all: [borrower, ...state.all.where((b) => b.id != borrower.id)],
    ),
  );

  /// Swaps in the edited borrower, keeping its place in the list.
  void replaced(BorrowerModel borrower) => emit(
    state.copyWith(
      all: [for (final b in state.all) b.id == borrower.id ? borrower : b],
    ),
  );

  void removed(String id) =>
      emit(state.copyWith(all: state.all.where((b) => b.id != id).toList()));
}
