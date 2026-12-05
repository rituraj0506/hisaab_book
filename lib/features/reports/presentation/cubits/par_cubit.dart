import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/models/par_models.dart';
import '../../domain/reports_repository.dart';

enum ParStatus { initial, loading, success, failure }

class ParState extends Equatable {
  const ParState({
    this.status = ParStatus.initial,
    this.bucket,
    this.search = '',
    this.report,
    this.errorMessage,
  });

  final ParStatus status;

  /// Bucket the list is narrowed to (null = every late loan).
  final String? bucket;
  final String search;

  /// Last report loaded (kept on screen while the next one loads).
  final ParReport? report;
  final String? errorMessage;

  ParState copyWith({
    ParStatus? status,
    String? Function()? bucket,
    String? search,
    ParReport? report,
    String? errorMessage,
  }) => ParState(
    status: status ?? this.status,
    bucket: bucket != null ? bucket() : this.bucket,
    search: search ?? this.search,
    report: report ?? this.report,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [status, bucket, search, report, errorMessage];
}

/// Portfolio at Risk on the Reports tab.
class ParCubit extends Cubit<ParState> {
  ParCubit(
    this._repository, {
    this.searchDelay = const Duration(milliseconds: 350),
  }) : super(const ParState());

  final ReportsRepository _repository;
  final Duration searchDelay;
  Timer? _searchTimer;
  int _seq = 0;

  Future<void> load() async {
    final seq = ++_seq;
    emit(state.copyWith(status: ParStatus.loading));
    try {
      final report = await _repository.par(
        bucket: state.bucket,
        search: state.search,
      );
      if (isClosed || seq != _seq) return;
      emit(state.copyWith(status: ParStatus.success, report: report));
    } catch (e) {
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          status: ParStatus.failure,
          errorMessage: e is ApiException
              ? e.message
              : 'Could not load. Check your internet.',
        ),
      );
    }
  }

  /// Show one bucket's loans; the same bucket again (or null) shows every late loan.
  void selectBucket(String? key) {
    final next = key == state.bucket ? null : key;
    emit(state.copyWith(bucket: () => next));
    load();
  }

  void search(String text) {
    if (text.trim() == state.search) return;
    emit(state.copyWith(search: text.trim()));
    _searchTimer?.cancel();
    _searchTimer = Timer(searchDelay, load);
  }

  @override
  Future<void> close() {
    _searchTimer?.cancel();
    return super.close();
  }
}
