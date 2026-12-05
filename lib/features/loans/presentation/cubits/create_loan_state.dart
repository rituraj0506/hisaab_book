part of 'create_loan_cubit.dart';

/// The four form steps, then the review screen.
enum CreateLoanStep { loan, interest, charges, repayment, review }

enum PreviewStatus { idle, loading, ready, failure }

enum SaveStatus { editing, saving, saved, failure }

class CreateLoanState extends Equatable {
  const CreateLoanState({
    required this.draft,
    this.borrower,
    this.step = CreateLoanStep.loan,
    this.stepError,
    this.preview,
    this.previewStatus = PreviewStatus.idle,
    this.previewError,
    this.saveStatus = SaveStatus.editing,
    this.saveError,
    this.saved,
  });

  final LoanDraft draft;
  final BorrowerModel? borrower;
  final CreateLoanStep step;

  /// Why "Next" did not move on (shown above the button).
  final String? stepError;

  /// Latest numbers from the server for the current draft.
  final LoanPreview? preview;
  final PreviewStatus previewStatus;
  final String? previewError;

  final SaveStatus saveStatus;
  final String? saveError;
  final LoanPreview? saved;

  bool get busy => saveStatus == SaveStatus.saving;

  /// The review screen may only save numbers that match the current draft.
  bool get canSave =>
      borrower != null &&
      previewStatus == PreviewStatus.ready &&
      preview != null &&
      saveStatus != SaveStatus.saving;

  CreateLoanState copyWith({
    LoanDraft? draft,
    BorrowerModel? borrower,
    CreateLoanStep? step,
    Object? stepError = _keepState,
    Object? preview = _keepState,
    PreviewStatus? previewStatus,
    Object? previewError = _keepState,
    SaveStatus? saveStatus,
    Object? saveError = _keepState,
    LoanPreview? saved,
  }) {
    T? pick<T>(Object? v, T? current) =>
        identical(v, _keepState) ? current : v as T?;
    return CreateLoanState(
      draft: draft ?? this.draft,
      borrower: borrower ?? this.borrower,
      step: step ?? this.step,
      stepError: pick<String>(stepError, this.stepError),
      preview: pick<LoanPreview>(preview, this.preview),
      previewStatus: previewStatus ?? this.previewStatus,
      previewError: pick<String>(previewError, this.previewError),
      saveStatus: saveStatus ?? this.saveStatus,
      saveError: pick<String>(saveError, this.saveError),
      saved: saved ?? this.saved,
    );
  }

  @override
  List<Object?> get props => [
    draft,
    borrower,
    step,
    stepError,
    preview,
    previewStatus,
    previewError,
    saveStatus,
    saveError,
    saved,
  ];
}

const Object _keepState = Object();
