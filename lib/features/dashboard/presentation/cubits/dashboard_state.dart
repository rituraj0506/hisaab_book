part of 'dashboard_cubit.dart';

enum DashboardStatus { initial, loading, success, failure }

class DashboardState extends Equatable {
  const DashboardState({
    this.status = DashboardStatus.initial,
    this.summary,
    this.errorMessage,
  });

  final DashboardStatus status;
  final DashboardSummaryModel? summary;
  final String? errorMessage;

  DashboardState copyWith({
    DashboardStatus? status,
    DashboardSummaryModel? summary,
    String? errorMessage,
  }) => DashboardState(
    status: status ?? this.status,
    summary: summary ?? this.summary,
    errorMessage: errorMessage,
  );

  @override
  List<Object?> get props => [status, summary, errorMessage];
}
