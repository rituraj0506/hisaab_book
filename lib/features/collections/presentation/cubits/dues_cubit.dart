import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/models/dues_models.dart';
import '../../domain/collections_repository.dart';

enum DuesStatus { loading, success, failure }

class DuesState extends Equatable {
  const DuesState({
    required this.mode,
    required this.dates,
    this.status = DuesStatus.loading,
    this.search = '',
    this.data,
    this.loadingMore = false,
    this.moreFailed = false,
    this.errorMessage,
  });

  final DuesMode mode;
  final DuesDates dates;
  final DuesStatus status;
  final String search;
  final DuesData? data;
  final bool loadingMore;

  /// The last next-page call failed: wait for "Try again" (no automatic retries).
  final bool moreFailed;
  final String? errorMessage;

  List<DueItem> get items => data?.items ?? const [];
  bool get hasMore => items.isNotEmpty && data?.nextCursor != null;

  DuesState copyWith({
    DuesMode? mode,
    DuesDates? dates,
    DuesStatus? status,
    String? search,
    DuesData? data,
    bool clearData = false,
    bool? loadingMore,
    bool? moreFailed,
    String? errorMessage,
  }) => DuesState(
    mode: mode ?? this.mode,
    dates: dates ?? this.dates,
    status: status ?? this.status,
    search: search ?? this.search,
    data: clearData ? null : (data ?? this.data),
    loadingMore: loadingMore ?? this.loadingMore,
    moreFailed: moreFailed ?? this.moreFailed,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [mode, dates, status, search, data, loadingMore, moreFailed, errorMessage];
}

/// Collections by date (client requirement #2): to collect / overdue on a date,
/// a month or a range; search; paging.
class DuesCubit extends Cubit<DuesState> {
  DuesCubit(
    this._repository, {
    DuesMode mode = DuesMode.collect,
    DuesPreset? preset,
    DateTime? today,
    this.searchDelay = const Duration(milliseconds: 350),
  }) : _today = today ?? DateTime.now(),
       super(
         DuesState(
           mode: mode,
           dates: DuesDates.of(
             preset ?? (mode == DuesMode.overdue ? DuesPreset.allLate : DuesPreset.today),
             today ?? DateTime.now(),
           ),
         ),
       );

  final CollectionsRepository _repository;
  final DateTime _today;
  final Duration searchDelay;
  Timer? _searchTimer;
  int _seq = 0;

  DateTime get today => DateTime(_today.year, _today.month, _today.day);

  Future<void> load() async {
    final seq = ++_seq;
    emit(state.copyWith(status: DuesStatus.loading, loadingMore: false, moreFailed: false));
    try {
      final data = await _repository.loadDues(
        mode: state.mode,
        from: state.dates.from,
        to: state.dates.to,
        search: state.search,
      );
      if (isClosed || seq != _seq) return; // a newer choice won
      emit(state.copyWith(status: DuesStatus.success, data: data));
    } catch (e) {
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          status: DuesStatus.failure,
          errorMessage: e is ApiException ? e.message : 'Could not load. Check your internet.',
        ),
      );
    }
  }

  Future<void> loadMore() async {
    final data = state.data;
    final cursor = data?.nextCursor;
    if (data == null || cursor == null || state.loadingMore || state.moreFailed || state.status != DuesStatus.success) {
      return;
    }
    final seq = _seq;
    emit(state.copyWith(loadingMore: true));
    try {
      final next = await _repository.loadDues(
        mode: state.mode,
        from: state.dates.from,
        to: state.dates.to,
        search: state.search,
        cursor: cursor,
      );
      if (isClosed || seq != _seq) return;
      emit(state.copyWith(data: data.followedBy(next), loadingMore: false));
    } catch (_) {
      if (!isClosed && seq == _seq) emit(state.copyWith(loadingMore: false, moreFailed: true));
    }
  }

  Future<void> retryMore() async {
    emit(state.copyWith(moreFailed: false));
    await loadMore();
  }

  /// "To collect" / "Overdue". Keeps a chosen date / range; a preset that does
  /// not fit the other mode (Today ↔ All late) becomes that mode's default.
  void selectMode(DuesMode mode) {
    if (mode == state.mode) return;
    final p = state.dates.preset;
    final dates = (mode == DuesMode.overdue && (p == DuesPreset.today || p == DuesPreset.nextWeek)) ||
            (mode == DuesMode.collect && p == DuesPreset.allLate)
        ? DuesDates.of(mode == DuesMode.overdue ? DuesPreset.allLate : DuesPreset.today, today)
        : state.dates;
    emit(state.copyWith(mode: mode, dates: dates, clearData: true));
    load();
  }

  /// Today / All late / Next 7 days / This month.
  void selectPreset(DuesPreset preset) {
    emit(state.copyWith(dates: DuesDates.of(preset, today), clearData: true));
    load();
  }

  /// One date from the picker.
  void selectDate(DateTime day) {
    final d = DateTime(day.year, day.month, day.day);
    emit(state.copyWith(dates: DuesDates(DuesPreset.date, d, d), clearData: true));
    load();
  }

  /// A from–to range from the picker (at most a year, like the server).
  void selectRange(DateTime from, DateTime to) {
    final a = DateTime(from.year, from.month, from.day);
    var b = DateTime(to.year, to.month, to.day);
    if (b.difference(a).inDays > 366) b = a.add(const Duration(days: 366));
    emit(state.copyWith(dates: DuesDates(DuesPreset.range, a, b), clearData: true));
    load();
  }

  /// Search after a short pause in typing.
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
