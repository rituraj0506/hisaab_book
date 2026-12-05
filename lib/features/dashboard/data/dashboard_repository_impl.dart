import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../domain/dashboard_repository.dart';
import 'models/dashboard_summary_model.dart';

/// Always the real API (no sample data): these are money numbers.
class DashboardRepositoryImpl implements DashboardRepository {
  DashboardRepositoryImpl(this._client);

  final DioClient _client;

  @override
  Future<DashboardSummaryModel> getSummary() async {
    final body = await _client.get<Map<String, dynamic>>(ApiEndPoint.dashboard);
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final dashboard = data['dashboard'];
    if (dashboard is! Map<String, dynamic>) {
      throw ApiException(
        'Could not read the home screen numbers. Pull down to try again.',
      );
    }
    return DashboardSummaryModel.fromJson(dashboard);
  }
}
