part of 'borrower_form_cubit.dart';

enum BorrowerFormStatus {
  editing,
  saving,
  saved,
  deletedMatch,

  /// Employee only: the mobile number is in use (whose is not told).
  mobileUsed,
  failure,
}

class BorrowerFormState extends Equatable {
  const BorrowerFormState({
    this.status = BorrowerFormStatus.editing,
    this.saved,
    this.restored = false,
    this.match,
    this.errorMessage,
  });

  final BorrowerFormStatus status;
  final BorrowerModel? saved;

  /// The saved borrower was a deleted one brought back.
  final bool restored;

  /// Set when the server says this person was deleted earlier.
  final DeletedBorrowerMatch? match;
  final String? errorMessage;

  bool get isSaving => status == BorrowerFormStatus.saving;

  @override
  List<Object?> get props => [status, saved, restored, match, errorMessage];
}
