import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart' show ApiException;
import '../../data/models/borrower_form_data.dart';
import '../../data/models/borrower_model.dart';
import '../../data/models/deleted_borrower_match.dart';
import '../../domain/borrowers_repository.dart';

part 'borrower_form_state.dart';

typedef AddBorrower = Future<BorrowerModel> Function(
  BorrowerFormData data, {
  bool confirmNew,
});

/// Saves the Add / Edit Borrower form, and restores a deleted borrower
/// when the "new" one turns out to be someone deleted earlier.
class BorrowerFormCubit extends Cubit<BorrowerFormState> {
  BorrowerFormCubit(BorrowersRepository repository)
    : _repository = repository,
      _add = repository.addBorrower,
      super(const BorrowerFormState());

  /// For an employee, who can add but not edit or restore.
  BorrowerFormCubit.addOnly(this._add)
    : _repository = null,
      super(const BorrowerFormState());

  final BorrowersRepository? _repository;
  final AddBorrower _add;

  bool get addOnly => _repository == null;

  Future<void> create(BorrowerFormData data, {bool confirmNew = false}) =>
      _run(() async {
        try {
          final b = await _add(data, confirmNew: confirmNew);
          return BorrowerFormState(status: BorrowerFormStatus.saved, saved: b);
        } on DeletedBorrowerMatch catch (match) {
          return BorrowerFormState(
            status: BorrowerFormStatus.deletedMatch,
            match: match,
          );
        } on ApiException catch (e) {
          if (e.code != 'BORROWER_MOBILE_EXISTS') rethrow;
          return const BorrowerFormState(status: BorrowerFormStatus.mobileUsed);
        }
      });

  /// Sends only the fields that changed. Nothing changed = nothing sent.
  Future<void> update(BorrowerModel original, BorrowerFormData data) =>
      _run(() async {
        final changes = data.changesFrom(original);
        final b = changes.isEmpty
            ? original
            : await _repository!.updateBorrower(original.id, changes);
        return BorrowerFormState(status: BorrowerFormStatus.saved, saved: b);
      });

  /// Restore the matched deleted borrower. Only filled fields are applied, so
  /// a blank form field never wipes details the old record already had.
  Future<void> restore(DeletedBorrowerMatch match, BorrowerFormData data) =>
      _run(() async {
        final b = await _repository!.restoreBorrower(
          match.borrowerId,
          changes: data.toCreateJson(),
        );
        return BorrowerFormState(
          status: BorrowerFormStatus.saved,
          saved: b,
          restored: true,
        );
      });

  /// Back to editing after the "deleted earlier" / "number in use" question.
  void dismissMatch() => emit(const BorrowerFormState());

  Future<void> _run(Future<BorrowerFormState> Function() action) async {
    if (state.isSaving) return; // ignore double taps
    emit(const BorrowerFormState(status: BorrowerFormStatus.saving));
    try {
      emit(await action());
    } catch (e) {
      emit(
        BorrowerFormState(
          status: BorrowerFormStatus.failure,
          errorMessage: e.toString(),
        ),
      );
    }
  }
}
