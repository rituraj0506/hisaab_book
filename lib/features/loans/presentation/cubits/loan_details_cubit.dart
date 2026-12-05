import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/models/loan_preview.dart';
import '../../domain/loans_repository.dart';

class LoanDetailsState extends Equatable {
  const LoanDetailsState({
    required this.loan,
    this.loading = false,
    this.loaded = false,
    this.errorMessage,
    this.version = 0,
  });

  /// What is known so far: the list item at first, then the full loan.
  final LoanPreview loan;
  final bool loading;

  /// The full loan (with the kisht schedule) has arrived.
  final bool loaded;
  final String? errorMessage;

  /// Goes up after every payment or undo, so the history reloads.
  final int version;

  /// Something changed on this loan while the page was open.
  bool get changed => version > 0;

  @override
  List<Object?> get props => [loan, loading, loaded, errorMessage, version];
}

/// One loan: shows the list item at once, then loads the full schedule.
class LoanDetailsCubit extends Cubit<LoanDetailsState> {
  LoanDetailsCubit(this._repository, LoanPreview initial)
    : super(LoanDetailsState(loan: initial));

  final LoansRepository _repository;

  Future<void> load() async {
    final id = state.loan.id;
    if (id == null) return;
    emit(
      LoanDetailsState(
        loan: state.loan,
        loading: true,
        loaded: state.loaded,
        version: state.version,
      ),
    );
    try {
      final loan = await _repository.getLoanDetails(id);
      if (!isClosed) {
        emit(
          LoanDetailsState(loan: loan, loaded: true, version: state.version),
        );
      }
    } catch (e) {
      if (isClosed) return;
      emit(
        LoanDetailsState(
          loan: state.loan,
          loaded: state.loaded,
          version: state.version,
          errorMessage: e is ApiException
              ? e.message
              : 'Could not load this loan. Check your internet.',
        ),
      );
    }
  }

  /// The loan after a payment or an undo (the server sends it back).
  void replaced(LoanPreview loan) => emit(
    LoanDetailsState(loan: loan, loaded: true, version: state.version + 1),
  );
}
