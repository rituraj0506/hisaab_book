import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/network/dio_client.dart';
import '../../data/models/loan_preview.dart';
import '../../domain/loans_repository.dart';

enum LoansListStatus { loading, success, failure }

class LoansListState extends Equatable {
  const LoansListState({
    this.status = LoansListStatus.loading,
    this.tab = LoanStatus.active,
    this.items = const [],
    this.nextCursor,
    this.loadingMore = false,
    this.search = '',
    this.counts = const {},
    this.errorMessage,
    this.numberPending = false,
    this.pendingCount = 0,
    this.assignedTo,
  });

  /// "Assigned to" filter (owner, 16 Dec 2026): null = all loans, "self" =
  /// the lender's own, else a dealer name.
  final String? assignedTo;

  /// Showing only open vehicle loans still waiting for their vehicle number.
  final bool numberPending;

  /// How many such loans there are (for the tab and Home).
  final int pendingCount;

  final LoansListStatus status;
  final LoanStatus tab;
  final List<LoanPreview> items;
  final String? nextCursor;
  final bool loadingMore;
  final String search;
  final Map<LoanStatus, int> counts;
  final String? errorMessage;

  bool get hasMore => nextCursor != null;

  LoansListState copyWith({
    LoansListStatus? status,
    LoanStatus? tab,
    List<LoanPreview>? items,
    String? nextCursor,
    bool clearCursor = false,
    bool? loadingMore,
    String? search,
    Map<LoanStatus, int>? counts,
    String? errorMessage,
    bool? numberPending,
    int? pendingCount,
    String? assignedTo,
    bool clearAssignedTo = false,
  }) => LoansListState(
    assignedTo: clearAssignedTo ? null : (assignedTo ?? this.assignedTo),
    numberPending: numberPending ?? this.numberPending,
    pendingCount: pendingCount ?? this.pendingCount,
    status: status ?? this.status,
    tab: tab ?? this.tab,
    items: items ?? this.items,
    nextCursor: clearCursor ? null : (nextCursor ?? this.nextCursor),
    loadingMore: loadingMore ?? this.loadingMore,
    search: search ?? this.search,
    counts: counts ?? this.counts,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [
    status,
    tab,
    items,
    nextCursor,
    loadingMore,
    search,
    counts,
    errorMessage,
    numberPending,
    pendingCount,
    assignedTo,
  ];
}

/// The Loans tab: active / closed tabs, search, paging.
class LoansListCubit extends Cubit<LoansListState> {
  LoansListCubit(
    this._repository, {
    this.searchDelay = const Duration(milliseconds: 350),
  }) : super(const LoansListState());

  final LoansRepository _repository;
  final Duration searchDelay;
  Timer? _searchTimer;
  int _seq = 0;

  /// Loads the first page (and the tab counts) again.
  Future<void> load() async {
    final seq = ++_seq;
    emit(
      state.copyWith(
        status: state.items.isEmpty ? LoansListStatus.loading : state.status,
      ),
    );
    try {
      final results = await Future.wait([
        _repository.listLoans(
          status: state.tab,
          search: state.search,
          numberPending: state.numberPending,
          assignedTo: state.assignedTo,
        ),
        _repository.loanCounts(),
        _pendingCount(),
      ]);
      if (isClosed || seq != _seq) return; // a newer search / tab won
      final page = results[0] as LoanPage;
      emit(
        state.copyWith(
          status: LoansListStatus.success,
          items: page.items,
          nextCursor: page.nextCursor,
          clearCursor: page.nextCursor == null,
          counts: results[1] as Map<LoanStatus, int>,
          pendingCount: results[2] as int,
        ),
      );
    } catch (e) {
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          status: LoansListStatus.failure,
          errorMessage: e is ApiException
              ? e.message
              : 'Could not load loans. Check your internet.',
        ),
      );
    }
  }

  /// Fresh numbers when the Loans tab is opened again (BUG-11): the list stays on
  /// screen while it loads, and a failure keeps it (pull down shows the error).
  /// If the list never loaded, this is a normal [load].
  Future<void> refresh() async {
    if (state.status != LoansListStatus.success) return load();
    final seq = ++_seq;
    try {
      final results = await Future.wait([
        _repository.listLoans(
          status: state.tab,
          search: state.search,
          numberPending: state.numberPending,
          assignedTo: state.assignedTo,
        ),
        _repository.loanCounts(),
        _pendingCount(),
      ]);
      if (isClosed || seq != _seq) return;
      final page = results[0] as LoanPage;
      emit(
        state.copyWith(
          items: page.items,
          nextCursor: page.nextCursor,
          clearCursor: page.nextCursor == null,
          counts: results[1] as Map<LoanStatus, int>,
          pendingCount: results[2] as int,
        ),
      );
    } catch (_) {
      // Keep what is on screen.
    }
  }

  Future<void> loadMore() async {
    final cursor = state.nextCursor;
    if (cursor == null ||
        state.loadingMore ||
        state.status != LoansListStatus.success) {
      return;
    }
    final seq = _seq;
    emit(state.copyWith(loadingMore: true));
    try {
      final page = await _repository.listLoans(
        status: state.tab,
        search: state.search,
        cursor: cursor,
        numberPending: state.numberPending,
        assignedTo: state.assignedTo,
      );
      if (isClosed || seq != _seq) return;
      emit(
        state.copyWith(
          items: [...state.items, ...page.items],
          nextCursor: page.nextCursor,
          clearCursor: page.nextCursor == null,
          loadingMore: false,
        ),
      );
    } catch (_) {
      if (!isClosed) emit(state.copyWith(loadingMore: false));
    }
  }

  void selectTab(LoanStatus tab) {
    if (tab == state.tab && !state.numberPending) return;
    emit(
      state.copyWith(
        tab: tab,
        numberPending: false,
        items: const [],
        clearCursor: true,
        status: LoansListStatus.loading,
      ),
    );
    load();
  }

  /// Only loans assigned to [value] ("self" or a dealer name); null = all.
  void filterAssignedTo(String? value) {
    if (value == state.assignedTo) return;
    emit(
      state.copyWith(
        assignedTo: value,
        clearAssignedTo: value == null,
        items: const [],
        clearCursor: true,
        status: LoansListStatus.loading,
      ),
    );
    load();
  }

  /// Only open vehicle loans still waiting for their vehicle number.
  void selectNumberPending() {
    if (state.numberPending) return;
    emit(
      state.copyWith(
        tab: LoanStatus.active,
        numberPending: true,
        items: const [],
        clearCursor: true,
        status: LoansListStatus.loading,
      ),
    );
    load();
  }

  /// A failed count never breaks the list.
  Future<int> _pendingCount() async {
    try {
      return await _repository.numberPendingCount();
    } catch (_) {
      return state.pendingCount;
    }
  }

  /// Search after a short pause in typing.
  void search(String text) {
    if (text.trim() == state.search) return;
    emit(state.copyWith(search: text.trim()));
    _searchTimer?.cancel();
    _searchTimer = Timer(searchDelay, load);
  }

  /// A loan was just saved: show it at the top without a reload.
  void added(LoanPreview loan) {
    if (state.tab != LoanStatus.active || state.search.isNotEmpty || state.numberPending || loan.numberPending) {
      load();
      return;
    }
    final counts = {...state.counts};
    counts[LoanStatus.active] = (counts[LoanStatus.active] ?? 0) + 1;
    emit(
      state.copyWith(
        status: LoansListStatus.success,
        items: [loan, ...state.items],
        counts: counts,
      ),
    );
  }

  @override
  Future<void> close() {
    _searchTimer?.cancel();
    return super.close();
  }
}
