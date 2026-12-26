import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../../staff/data/models/staff_models.dart';
import '../domain/approvals_repository.dart';

/// Talks to the backend's /collection-requests API.
class ApprovalsRepositoryImpl implements ApprovalsRepository {
  ApprovalsRepositoryImpl(this._client);

  final DioClient _client;

  @override
  Future<ApprovalList> getCollections({
    CollectionStatus status = CollectionStatus.pending,
    String? employeeId,
    String? cursor,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.collectionRequests,
      query: {
        'status': status.name,
        'employeeId': ?employeeId,
        'cursor': ?cursor,
      },
    );
    final data = body['data'] as Map<String, dynamic>;
    return (
      items: [
        for (final c in data['items'] as List<dynamic>)
          StaffCollection.fromJson(c as Map<String, dynamic>),
      ],
      next: data['next'] as String?,
      waiting: [
        for (final w
            in (data['waiting'] as List<dynamic>).cast<Map<String, dynamic>>())
          (
            id: w['employeeId'] as String,
            name: w['name'] as String,
            count: (w['count'] as num).toInt(),
            amount: (w['amount'] as num).toDouble(),
          ),
      ],
    );
  }

  @override
  Future<void> approve(String id) async {
    await _client.post<dynamic>(ApiEndPoint.collectionApprove(id));
  }

  @override
  Future<void> reject(String id, {required String reason}) async {
    await _client.post<dynamic>(
      ApiEndPoint.collectionReject(id),
      data: {'reason': reason},
    );
  }
}
