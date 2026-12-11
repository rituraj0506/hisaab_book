import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../domain/collections_repository.dart';
import 'models/collection_models.dart';
import 'models/dues_models.dart';

/// Always the real API: these are money numbers.
class CollectionsRepositoryImpl implements CollectionsRepository {
  CollectionsRepositoryImpl(this._client);

  final DioClient _client;

  @override
  Future<CollectionsData> load({
    required CollectionView view,
    int days = 7,
    String search = '',
    String? cursor,
    int limit = 30,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.collections,
      query: {
        'view': view.api,
        'days': days,
        if (search.trim().isNotEmpty) 'search': search.trim(),
        'limit': limit,
        'cursor': ?cursor,
      },
    );
    return CollectionsData.fromJson(body['data'] as Map<String, dynamic>);
  }

  @override
  Future<DuesData> loadDues({
    required DuesMode mode,
    DateTime? from,
    DateTime? to,
    String search = '',
    String? cursor,
    int limit = 30,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.collectionDues,
      query: {
        'mode': mode.api,
        if (from != null) 'from': duesYmd(from),
        if (to != null) 'to': duesYmd(to),
        if (search.trim().isNotEmpty) 'search': search.trim(),
        'limit': limit,
        'cursor': ?cursor,
      },
    );
    return DuesData.fromJson(body['data'] as Map<String, dynamic>);
  }
}
