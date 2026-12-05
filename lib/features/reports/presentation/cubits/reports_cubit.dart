import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/models/kamai_models.dart';
import '../../domain/reports_repository.dart';

enum ReportsStatus { initial, loading, success, failure }

class ReportsState extends Equatable {
  const ReportsState({
    this.status = ReportsStatus.initial,
    this.period = KamaiPeriod.month,
    this.year,
    this.kamai,
    this.errorMessage,
  });

  final ReportsStatus status;
  final KamaiPeriod period;

  /// Year shown in the month view (null = this year).
  final int? year;

  /// Last report loaded (kept on screen while the next one loads).
  final KamaiReport? kamai;
  final String? errorMessage;

  ReportsState copyWith({
    ReportsStatus? status,
    KamaiPeriod? period,
    int? year,
    KamaiReport? kamai,
    String? errorMessage,
  }) => ReportsState(
    status: status ?? this.status,
    period: period ?? this.period,
    year: year ?? this.year,
    kamai: kamai ?? this.kamai,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [status, period, year, kamai, errorMessage];
}

/// Reports tab: kamai by month (one year at a time) or by year.
class ReportsCubit extends Cubit<ReportsState> {
  ReportsCubit(this._repository) : super(const ReportsState());

  final ReportsRepository _repository;
  int _seq = 0;

  Future<void> load() async {
    final seq = ++_seq;
    emit(state.copyWith(status: ReportsStatus.loading));
    try {
      final kamai = await _repository.kamai(
        period: state.period,
        year: state.year,
      );
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          status: ReportsStatus.success,
          kamai: kamai,
          year: kamai.year,
        ),
      );
    } catch (e) {
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          status: ReportsStatus.failure,
          errorMessage: e is ApiException
              ? e.message
              : 'Could not load. Check your internet.',
        ),
      );
    }
  }

  void setPeriod(KamaiPeriod period) {
    if (period == state.period) return;
    emit(state.copyWith(period: period));
    load();
  }

  /// Month view: show another year (kept between first loan year and this year).
  void setYear(int year) {
    final k = state.kamai;
    if (k != null && (year < k.firstYear || year > k.lastYear)) return;
    if (year == state.year) return;
    emit(state.copyWith(year: year));
    load();
  }
}
