part of 'deleted_borrowers_cubit.dart';

enum DeletedBorrowersStatus { loading, success, failure }

class DeletedBorrowersState extends Equatable {
  const DeletedBorrowersState({
    this.status = DeletedBorrowersStatus.loading,
    this.items = const [],
    this.restoringIds = const {},
    this.restored = const [],
    this.errorMessage,
  });

  final DeletedBorrowersStatus status;
  final List<BorrowerModel> items;

  /// Rows whose Restore button is spinning.
  final Set<String> restoringIds;

  /// Restored on this screen; handed back to the Borrowers list on close.
  final List<BorrowerModel> restored;
  final String? errorMessage;

  DeletedBorrowersState copyWith({
    DeletedBorrowersStatus? status,
    List<BorrowerModel>? items,
    Set<String>? restoringIds,
    List<BorrowerModel>? restored,
    String? errorMessage,
  }) => DeletedBorrowersState(
    status: status ?? this.status,
    items: items ?? this.items,
    restoringIds: restoringIds ?? this.restoringIds,
    restored: restored ?? this.restored,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [
    status,
    items,
    restoringIds,
    restored,
    errorMessage,
  ];
}
