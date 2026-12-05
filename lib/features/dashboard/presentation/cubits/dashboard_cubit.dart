import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/models/dashboard_summary_model.dart';
import '../../domain/dashboard_repository.dart';

part 'dashboard_state.dart';

class DashboardCubit extends Cubit<DashboardState> {
  DashboardCubit(this._repository) : super(const DashboardState());

  final DashboardRepository _repository;
  int _seq = 0;

  /// Loads the numbers again; the last ones stay on screen meanwhile.
  Future<void> load() async {
    final seq = ++_seq;
    emit(state.copyWith(status: DashboardStatus.loading));
    try {
      final summary = await _repository.getSummary();
      if (isClosed || seq != _seq) return;
      emit(DashboardState(status: DashboardStatus.success, summary: summary));
    } catch (e) {
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          status: DashboardStatus.failure,
          errorMessage: e is ApiException
              ? e.message
              : 'Could not load. Check your internet.',
        ),
      );
    }
  }
}
