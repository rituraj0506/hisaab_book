part of 'borrower_profile_cubit.dart';

class BorrowerProfileState extends Equatable {
  const BorrowerProfileState({
    required this.borrower,
    this.loading = false,
    this.loaded = false,
    this.deleting = false,
    this.deleteResult,
    this.errorMessage,
    this.gone = false,
  });

  /// The server no longer has this borrower (removed on another phone).
  final bool gone;

  final BorrowerModel borrower;
  final bool loading;

  /// Full record (history, past loans) has arrived from the server.
  final bool loaded;
  final bool deleting;

  /// Set once the borrower was deleted; the page then closes.
  final BorrowerDeleteResult? deleteResult;
  final String? errorMessage;

  BorrowerProfileState copyWith({
    BorrowerModel? borrower,
    bool? loading,
    bool? loaded,
    bool? deleting,
    BorrowerDeleteResult? deleteResult,
    String? errorMessage,
    bool clearError = false,
    bool? gone,
  }) => BorrowerProfileState(
    gone: gone ?? this.gone,
    borrower: borrower ?? this.borrower,
    loading: loading ?? this.loading,
    loaded: loaded ?? this.loaded,
    deleting: deleting ?? this.deleting,
    deleteResult: deleteResult ?? this.deleteResult,
    errorMessage: clearError ? null : (errorMessage ?? this.errorMessage),
  );

  @override
  List<Object?> get props => [
    borrower,
    loading,
    loaded,
    deleting,
    deleteResult,
    errorMessage,
    gone,
  ];
}
