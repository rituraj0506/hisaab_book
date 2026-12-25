part of 'borrowers_cubit.dart';

enum BorrowersStatus { initial, loading, success, failure }

class BorrowersState extends Equatable {
  const BorrowersState({
    this.status = BorrowersStatus.initial,
    this.all = const [],
    this.query = '',
    this.errorMessage,
  });

  final BorrowersStatus status;
  final List<BorrowerModel> all;
  final String query;
  final String? errorMessage;

  /// All borrowers, narrowed only by the search box.
  List<BorrowerModel> get visible {
    if (query.trim().isEmpty) return all;
    return all.where((b) => b.matches(query)).toList();
  }

  BorrowersState copyWith({
    BorrowersStatus? status,
    List<BorrowerModel>? all,
    String? query,
    String? errorMessage,
  }) => BorrowersState(
    status: status ?? this.status,
    all: all ?? this.all,
    query: query ?? this.query,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [status, all, query, errorMessage];
}
