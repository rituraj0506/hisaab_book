import 'dart:async';
import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../borrowers/data/models/borrower_model.dart';
import '../../data/models/loan_correction.dart';
import '../../data/models/loan_draft.dart';
import '../../data/models/loan_preview.dart';
import '../../domain/loans_repository.dart';

part 'create_loan_state.dart';

/// The "Give loan" form: holds what is typed, asks the server for the numbers
/// (debounced) after every change, and saves once.
class CreateLoanCubit extends Cubit<CreateLoanState> {
  CreateLoanCubit(
    this._repository, {
    BorrowerModel? borrower,
    DateTime? today,
    this.debounce = const Duration(milliseconds: 350),
    String Function()? newIdempotencyKey,
    this.correcting,
  }) : _idempotencyKey = (newIdempotencyKey ?? _randomKey)(),
       super(
         CreateLoanState(
           borrower:
               borrower ??
               (correcting == null
                   ? null
                   : BorrowerModel(
                       id: correcting.borrowerId ?? '',
                       name: correcting.borrowerName ?? 'Borrower',
                       mobile: correcting.borrowerMobile ?? '',
                     )),
           draft: correcting != null
               ? draftFromLoan(correcting)
               : LoanDraft(
                   borrowerId: borrower?.id,
                   givenOn: _dateOnly(today ?? DateTime.now()),
                 ),
         ),
       );

  /// The saved loan being corrected (owner, 18 Dec 2026), or null for a new
  /// loan. Its borrower cannot change; saving corrects it in place.
  final LoanPreview? correcting;

  final LoansRepository _repository;
  final Duration debounce;

  /// One key for this form: a retry after a network error can never make a
  /// second loan.
  final String _idempotencyKey;

  Timer? _timer;
  int _previewSeq = 0;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _randomKey() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  /// Fills the suggested loan number ("Loan-13") unless one was typed.
  Future<void> init() async {
    if (correcting != null) {
      _schedulePreview(now: true); // the loan's own number stays
      return;
    }
    try {
      final number = await _repository.nextLoanNumber();
      if (isClosed || state.draft.loanNumber.isNotEmpty) return;
      emit(state.copyWith(draft: state.draft.copyWith(loanNumber: number)));
    } catch (_) {
      // Not important: the server gives the next number when saving.
    }
  }

  void selectBorrower(BorrowerModel b) {
    if (correcting != null) return; // a loan's borrower never changes
    emit(
      state.copyWith(
        borrower: b,
        draft: state.draft.copyWith(borrowerId: b.id),
        stepError: null,
      ),
    );
  }

  /// Any change to the form. Numbers are fetched again after a short pause.
  void update(LoanDraft Function(LoanDraft d) change) {
    final draft = change(state.draft);
    if (draft == state.draft) return;
    emit(
      state.copyWith(
        draft: draft,
        stepError: null,
        saveError: null,
        saveStatus: SaveStatus.editing,
      ),
    );
    _schedulePreview();
  }

  void _schedulePreview({bool now = false}) {
    _timer?.cancel();
    final missing = state.draft.missing;
    if (missing != null) {
      _previewSeq++; // drop any answer still on its way
      emit(
        state.copyWith(
          preview: null,
          previewStatus: PreviewStatus.idle,
          previewError: null,
        ),
      );
      return;
    }
    emit(state.copyWith(previewStatus: PreviewStatus.loading));
    if (now) {
      _fetchPreview();
    } else {
      _timer = Timer(debounce, _fetchPreview);
    }
  }

  Future<void> _fetchPreview() async {
    final seq = ++_previewSeq;
    final draft = state.draft;
    try {
      final preview = await _repository.previewLoan(draft);
      if (isClosed || seq != _previewSeq) return; // a newer change won
      emit(
        state.copyWith(
          preview: preview,
          previewStatus: PreviewStatus.ready,
          previewError: null,
        ),
      );
    } on ApiException catch (e) {
      if (isClosed || seq != _previewSeq) return;
      emit(
        state.copyWith(
          preview: null,
          previewStatus: PreviewStatus.failure,
          previewError: e.message,
        ),
      );
    } catch (e) {
      if (isClosed || seq != _previewSeq) return;
      emit(
        state.copyWith(
          preview: null,
          previewStatus: PreviewStatus.failure,
          previewError: 'Could not work out the numbers. Check your internet.',
        ),
      );
    }
  }

  /// Fetch again now (e.g. "Try again" after no internet).
  void retryPreview() => _schedulePreview(now: true);

  /// What stops [step] from being complete, or null.
  String? problemIn(CreateLoanStep step) {
    final d = state.draft;
    switch (step) {
      case CreateLoanStep.loan:
        if (state.borrower == null) {
          return 'Choose who you are giving the loan to';
        }
        if ((d.principal ?? 0) <= 0) return 'Enter the loan amount';
        return null;
      case CreateLoanStep.interest:
        if (d.kind == LoanKind.byaj) {
          return (d.ratePercent ?? 0) > 0 ? null : 'Enter the interest rate';
        }
        if (d.interestMode == InterestMode.rate && d.ratePercent == null) {
          return 'Enter the interest rate';
        }
        if (d.interestMode == InterestMode.amount && d.interestAmount == null) {
          return 'Enter the interest amount';
        }
        return null;
      case CreateLoanStep.charges:
        for (final c in d.charges) {
          if (c.name.trim().isEmpty) return 'Every charge needs a name';
          if (c.amount == null && c.percent == null) {
            return 'Enter the amount for ${c.name}';
          }
        }
        return null;
      case CreateLoanStep.repayment:
        return d.missing;
      case CreateLoanStep.review:
        return null;
    }
  }

  /// "Next" / "Review loan". Stays on the step and says why if something is
  /// missing.
  void next() {
    final problem = problemIn(state.step);
    if (problem != null) {
      emit(state.copyWith(stepError: problem));
      return;
    }
    final nextStep = CreateLoanStep.values[state.step.index + 1];
    emit(state.copyWith(step: nextStep, stepError: null));
    if (nextStep == CreateLoanStep.review &&
        state.previewStatus != PreviewStatus.ready) {
      _schedulePreview(now: true);
    }
  }

  /// Back one step. false = already on the first step (leave the page).
  bool back() {
    if (state.step == CreateLoanStep.loan) return false;
    emit(
      state.copyWith(
        step: CreateLoanStep.values[state.step.index - 1],
        stepError: null,
        saveError: null,
      ),
    );
    return true;
  }

  /// Jump to an earlier step from the step bar or the review screen.
  void goTo(CreateLoanStep step) {
    if (step.index >= state.step.index) return;
    emit(state.copyWith(step: step, stepError: null, saveError: null));
  }

  Future<void> save() async {
    if (!state.canSave) return;
    emit(state.copyWith(saveStatus: SaveStatus.saving, saveError: null));
    try {
      final saved = correcting != null
          ? await _repository.correctLoan(correcting!.id!, state.draft)
          : await _repository.createLoan(
              state.draft,
              idempotencyKey: _idempotencyKey,
            );
      if (isClosed) return;
      emit(state.copyWith(saveStatus: SaveStatus.saved, saved: saved));
    } on ApiException catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          saveStatus: SaveStatus.failure,
          saveError: e.code == 'LOAN_NUMBER_TAKEN'
              ? '${e.message} You can change it on the first step.'
              : e.message,
        ),
      );
    } catch (_) {
      if (isClosed) return;
      emit(
        state.copyWith(
          saveStatus: SaveStatus.failure,
          saveError: 'Could not save. Check your internet and try again.',
        ),
      );
    }
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    return super.close();
  }
}
