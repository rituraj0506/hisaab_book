import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/models/collection_models.dart';
import '../../domain/collections_repository.dart';

enum CollectionsStatus { loading, success, failure }

class CollectionsState extends Equatable {
  const CollectionsState({
    this.status = CollectionsStatus.loading,
    this.view = CollectionView.today,
    this.days = 7,
    this.search = '',
    this.data,
    this.loadingMore = false,
    this.moreFailed = false,
    this.errorMessage,
  });

  final CollectionsStatus status;
  final CollectionView view;

  /// "Coming up" looks this many days ahead.
  final int days;
  final String search;

  /// Last data loaded (kept while a new view loads, so the totals stay on screen).
  final CollectionsData? data;

  /// The next page is on its way.
  final bool loadingMore;

  /// The last next-page call failed: wait for the lender to tap "Try again"
  /// (no automatic retries, so a bad network is not hammered).
  final bool moreFailed;
  final String? errorMessage;

  /// More loans after the ones on screen.
  bool get hasMore => items.isNotEmpty && data?.nextCursor != null;

  /// Items for the view on screen (empty while another view is loading).
  List<CollectionItem> get items =>
      data != null && data!.view == view && data!.days == days
      ? data!.items
      : const [];

  CollectionsState copyWith({
    CollectionsStatus? status,
    CollectionView? view,
    int? days,
    String? search,
    CollectionsData? data,
    bool? loadingMore,
    bool? moreFailed,
    String? errorMessage,
  }) => CollectionsState(
    status: status ?? this.status,
    view: view ?? this.view,
    days: days ?? this.days,
    search: search ?? this.search,
    data: data ?? this.data,
    loadingMore: loadingMore ?? this.loadingMore,
    moreFailed: moreFailed ?? this.moreFailed,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [
    status,
    view,
    days,
    search,
    data,
    loadingMore,
    moreFailed,
    errorMessage,
  ];
}

/// Collections screen: late / due today / coming up, search.
class CollectionsCubit extends Cubit<CollectionsState> {
  CollectionsCubit(
    this._repository, {
    CollectionView view = CollectionView.today,
    this.searchDelay = const Duration(milliseconds: 350),
  }) : super(CollectionsState(view: view));

  final CollectionsRepository _repository;
  final Duration searchDelay;
  Timer? _searchTimer;
  int _seq = 0;

  Future<void> load() async {
    final seq = ++_seq;
    emit(
      state.copyWith(
        status: CollectionsStatus.loading,
        loadingMore: false,
        moreFailed: false,
      ),
    );
    try {
      final data = await _repository.load(
        view: state.view,
        days: state.days,
        search: state.search,
      );
      if (isClosed || seq != _seq) return; // a newer tab / search won
      emit(state.copyWith(status: CollectionsStatus.success, data: data));
    } catch (e) {
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          status: CollectionsStatus.failure,
          errorMessage: e is ApiException
              ? e.message
              : 'Could not load. Check your internet.',
        ),
      );
    }
  }

  /// Next page, when the list is scrolled near its end. Ignored while one is
  /// loading, or after a failure until [retryMore].
  Future<void> loadMore() async {
    final data = state.data;
    final cursor = data?.nextCursor;
    if (data == null ||
        cursor == null ||
        state.loadingMore ||
        state.moreFailed ||
        state.status != CollectionsStatus.success) {
      return;
    }
    final seq = _seq;
    emit(state.copyWith(loadingMore: true));
    try {
      final next = await _repository.load(
        view: state.view,
        days: state.days,
        search: state.search,
        cursor: cursor,
      );
      if (isClosed || seq != _seq) return; // the list was reloaded meanwhile
      emit(state.copyWith(data: data.followedBy(next), loadingMore: false));
    } catch (_) {
      if (!isClosed && seq == _seq) {
        emit(state.copyWith(loadingMore: false, moreFailed: true));
      }
    }
  }

  /// "Try again" under the list after a failed next page.
  Future<void> retryMore() async {
    emit(state.copyWith(moreFailed: false));
    await loadMore();
  }

  void selectView(CollectionView view) {
    if (view == state.view) return;
    emit(state.copyWith(view: view));
    load();
  }

  void setDays(int days) {
    if (days == state.days) return;
    emit(state.copyWith(days: days));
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
