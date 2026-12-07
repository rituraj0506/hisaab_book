import 'dart:async';
import 'dart:math';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../../loans/data/models/loan_preview.dart';
import '../../data/models/payment_models.dart';
import '../../domain/payments_repository.dart';

enum SplitStatus { idle, loading, ready, failure }

class CollectPaymentState extends Equatable {
  const CollectPaymentState({
    this.amount,
    required this.date,
    this.mode = PaymentMode.cash,
    this.purpose = PaymentPurpose.kisht,
    this.note = '',
    this.preview,
    this.splitStatus = SplitStatus.idle,
    this.splitError,
    this.saving = false,
    this.saveError,
    this.result,
  });

  final double? amount;
  final DateTime date;
  final PaymentMode mode;

  /// Kisht (default) or only penalty (owner, 6 Dec 2026).
  final PaymentPurpose purpose;
  final String note;
  final PaymentPreview? preview;
  final SplitStatus splitStatus;
  final String? splitError;
  final bool saving;
  final String? saveError;
  final PaymentResult? result;

  /// Saving is allowed only for numbers the server has just checked.
  bool get canSave =>
      (amount ?? 0) > 0 &&
      splitStatus == SplitStatus.ready &&
      preview != null &&
      !saving;

  CollectPaymentState copyWith({
    Object? amount = _keep,
    DateTime? date,
    PaymentMode? mode,
    PaymentPurpose? purpose,
    String? note,
    Object? preview = _keep,
    SplitStatus? splitStatus,
    Object? splitError = _keep,
    bool? saving,
    Object? saveError = _keep,
    PaymentResult? result,
  }) {
    T? pick<T>(Object? v, T? current) =>
        identical(v, _keep) ? current : v as T?;
    return CollectPaymentState(
      amount: pick<double>(amount, this.amount),
      date: date ?? this.date,
      mode: mode ?? this.mode,
      purpose: purpose ?? this.purpose,
      note: note ?? this.note,
      preview: pick<PaymentPreview>(preview, this.preview),
      splitStatus: splitStatus ?? this.splitStatus,
      splitError: pick<String>(splitError, this.splitError),
      saving: saving ?? this.saving,
      saveError: pick<String>(saveError, this.saveError),
      result: result ?? this.result,
    );
  }

  @override
  List<Object?> get props => [
    amount,
    date,
    mode,
    purpose,
    note,
    preview,
    splitStatus,
    splitError,
    saving,
    saveError,
    result,
  ];
}

const Object _keep = Object();

/// "Collect payment" sheet: amount, date, mode, note; shows where the money
/// goes (asked from the server after a short pause) and saves once.
class CollectPaymentCubit extends Cubit<CollectPaymentState> {
  CollectPaymentCubit(
    this._repository,
    this.loan, {
    DateTime? today,
    this.debounce = const Duration(milliseconds: 350),
    String Function()? newIdempotencyKey,
    PaymentPurpose purpose = PaymentPurpose.kisht,
  }) : _key = (newIdempotencyKey ?? _randomKey)(),
       super(
         CollectPaymentState(
           date: _dateOnly(today ?? DateTime.now()),
           purpose: purpose,
         ),
       );

  final PaymentsRepository _repository;
  final LoanPreview loan;
  final Duration debounce;

  /// One key per sheet: a retry after a network error cannot take the money twice.
  final String _key;
  Timer? _timer;
  int _seq = 0;

  static DateTime _dateOnly(DateTime d) => DateTime(d.year, d.month, d.day);

  static String _randomKey() {
    final r = Random.secure();
    return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
  }

  void setAmount(double? amount) {
    if (amount == state.amount) return;
    emit(state.copyWith(amount: amount, saveError: null));
    _schedule();
  }

  void setDate(DateTime date) {
    emit(state.copyWith(date: _dateOnly(date), saveError: null));
    _schedule();
  }

  void setMode(PaymentMode mode) => emit(state.copyWith(mode: mode));

  /// Kisht or penalty. The amount typed for the other one no longer fits, so it is cleared.
  void setPurpose(PaymentPurpose purpose) {
    if (purpose == state.purpose) return;
    _timer?.cancel();
    _seq++;
    emit(
      state.copyWith(
        purpose: purpose,
        amount: null,
        preview: null,
        splitStatus: SplitStatus.idle,
        splitError: null,
        saveError: null,
      ),
    );
  }

  void setNote(String note) => emit(state.copyWith(note: note));

  void _schedule() {
    _timer?.cancel();
    if ((state.amount ?? 0) <= 0) {
      _seq++;
      emit(
        state.copyWith(
          preview: null,
          splitStatus: SplitStatus.idle,
          splitError: null,
        ),
      );
      return;
    }
    emit(state.copyWith(splitStatus: SplitStatus.loading));
    _timer = Timer(debounce, _fetch);
  }

  Future<void> _fetch() async {
    final seq = ++_seq;
    final loanId = loan.id;
    if (loanId == null) return;
    try {
      final p = await _repository.previewPayment(
        loanId,
        amount: state.amount!,
        date: state.date,
        purpose: state.purpose,
      );
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          preview: p,
          splitStatus: SplitStatus.ready,
          splitError: null,
        ),
      );
    } catch (e) {
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          preview: null,
          splitStatus: SplitStatus.failure,
          splitError: e is ApiException
              ? e.message
              : 'Could not check this amount. Check your internet.',
        ),
      );
    }
  }

  Future<void> save() async {
    if (!state.canSave || loan.id == null) return;
    emit(state.copyWith(saving: true, saveError: null));
    try {
      final result = await _repository.collectPayment(
        loan.id!,
        amount: state.amount!,
        date: state.date,
        mode: state.mode,
        note: state.note,
        idempotencyKey: _key,
        purpose: state.purpose,
      );
      if (!isClosed) emit(state.copyWith(saving: false, result: result));
    } catch (e) {
      if (isClosed) return;
      emit(
        state.copyWith(
          saving: false,
          saveError: e is ApiException
              ? e.message
              : 'Could not save. Check your internet and try again.',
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
