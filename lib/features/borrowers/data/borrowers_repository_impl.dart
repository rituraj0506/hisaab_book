import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../domain/borrowers_repository.dart';
import 'models/borrower_form_data.dart';
import 'models/borrower_model.dart';
import 'models/deleted_borrower_match.dart';

/// Talks to the backend's /borrowers API (always real, like auth).
class BorrowersRepositoryImpl implements BorrowersRepository {
  BorrowersRepositoryImpl(this._client);

  final DioClient _client;

  /// Backend allows at most 50 per page.
  static const _pageSize = 50;

  /// Safety stop so a bad cursor can never loop forever (= 5,000 borrowers).
  static const _maxPages = 100;

  @override
  Future<List<BorrowerModel>> getBorrowers() => _listAll(status: null);

  @override
  Future<List<BorrowerModel>> getDeletedBorrowers() =>
      _listAll(status: 'deleted');

  Future<List<BorrowerModel>> _listAll({String? status}) async {
    final all = <BorrowerModel>[];
    String? cursor;
    for (var page = 0; page < _maxPages; page++) {
      final body = await _client.get<Map<String, dynamic>>(
        ApiEndPoint.borrowers,
        query: {'limit': _pageSize, 'status': ?status, 'cursor': ?cursor},
      );
      final data = body['data'] as Map<String, dynamic>;
      all.addAll(
        (data['items'] as List<dynamic>).map(
          (e) => BorrowerModel.fromJson(e as Map<String, dynamic>),
        ),
      );
      cursor = data['nextCursor'] as String?;
      if (cursor == null) break;
    }
    return all;
  }

  @override
  Future<BorrowerModel> getBorrower(String id) async =>
      _borrowerFrom(await _client.get(ApiEndPoint.borrower(id)));

  @override
  Future<BorrowerModel> addBorrower(
    BorrowerFormData data, {
    bool confirmNew = false,
  }) async {
    try {
      return _borrowerFrom(
        await _client.post(
          ApiEndPoint.borrowers,
          data: {...data.toCreateJson(), if (confirmNew) 'confirmNew': true},
        ),
      );
    } on ApiException catch (e) {
      if (e.code == DeletedBorrowerMatch.code && e.data != null) {
        throw DeletedBorrowerMatch.fromJson(e.message, e.data!);
      }
      rethrow;
    }
  }

  @override
  Future<BorrowerModel> updateBorrower(
    String id,
    Map<String, dynamic> changes,
  ) async => _borrowerFrom(
    await _client.patch(ApiEndPoint.borrower(id), data: changes),
  );

  @override
  Future<BorrowerDeleteResult> deleteBorrower(String id) async {
    final body = await _client.delete<Map<String, dynamic>>(
      ApiEndPoint.borrower(id),
    );
    final data = body['data'] as Map<String, dynamic>;
    return data['result'] == 'archived'
        ? BorrowerDeleteResult.archived
        : BorrowerDeleteResult.deleted;
  }

  @override
  Future<BorrowerModel> restoreBorrower(
    String id, {
    Map<String, dynamic> changes = const {},
  }) async => _borrowerFrom(
    await _client.post(ApiEndPoint.borrowerRestore(id), data: changes),
  );

  BorrowerModel _borrowerFrom(dynamic body) {
    final data = (body as Map<String, dynamic>)['data'] as Map<String, dynamic>;
    return BorrowerModel.fromJson(data['borrower'] as Map<String, dynamic>);
  }
}
