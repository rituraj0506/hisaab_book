import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../../borrowers/data/models/borrower_form_data.dart';
import '../../loans/data/models/loan_draft.dart' show LoanDraft;
import '../../payments/data/models/payment_models.dart'
    show PaymentMode, PaymentPurpose;
import '../../reports/data/models/statement_models.dart';
import '../../reports/data/reports_repository_impl.dart';
import '../domain/staff_repository.dart';
import 'models/staff_models.dart';

/// Talks to the backend's /staff API.
class StaffRepositoryImpl implements StaffRepository {
  StaffRepositoryImpl(this._client);

  final DioClient _client;

  Future<Map<String, dynamic>> _get(
    String path, {
    Map<String, dynamic>? query,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(path, query: query);
    return body['data'] as Map<String, dynamic>;
  }

  @override
  Future<StaffHome> getHome() async => StaffHome.fromJson(
    (await _get(ApiEndPoint.staffHome))['home'] as Map<String, dynamic>,
  );

  @override
  Future<List<StaffBorrower>> getBorrowers(StaffView view) async {
    final data = await _get(
      ApiEndPoint.staffBorrowers,
      query: {'view': view.name},
    );
    return [
      for (final b in data['items'] as List<dynamic>)
        StaffBorrower.fromJson(b as Map<String, dynamic>),
    ];
  }

  @override
  Future<StaffBorrower> getBorrower(String id) async => StaffBorrower.fromJson(
    (await _get(ApiEndPoint.staffBorrower(id)))['borrower']
        as Map<String, dynamic>,
  );

  @override
  Future<StaffBorrower> addBorrower(
    BorrowerFormData data, {
    bool confirmNew = false,
  }) async {
    final body = await _client.post<Map<String, dynamic>>(
      ApiEndPoint.staffBorrowers,
      data: {...data.toCreateJson(), if (confirmNew) 'confirmNew': true},
    );
    return StaffBorrower.fromJson(
      (body['data'] as Map<String, dynamic>)['borrower']
          as Map<String, dynamic>,
    );
  }

  StaffCollection _collection(dynamic body) => StaffCollection.fromJson(
    ((body as Map<String, dynamic>)['data']
            as Map<String, dynamic>)['collection']
        as Map<String, dynamic>,
  );

  @override
  Future<StaffCollection> collect(
    String loanId, {
    required double amount,
    required DateTime date,
    required PaymentMode mode,
    required PaymentPurpose purpose,
    String? note,
    required String idempotencyKey,
  }) async {
    final trimmed = note?.trim() ?? '';
    return _collection(
      await _client.post(
        ApiEndPoint.staffCollect(loanId),
        data: {
          'amount': amount,
          'date': LoanDraft.ymd(date),
          'mode': mode.name,
          'purpose': purpose.name,
          if (trimmed.isNotEmpty) 'note': trimmed,
        },
        headers: {'Idempotency-Key': idempotencyKey},
      ),
    );
  }

  @override
  Future<({List<StaffCollection> items, String? next})> getCollections({
    String? before,
  }) async {
    final data = await _get(
      ApiEndPoint.staffCollections,
      query: {'before': ?before},
    );
    return (
      items: [
        for (final c in data['items'] as List<dynamic>)
          StaffCollection.fromJson(c as Map<String, dynamic>),
      ],
      next: data['next'] as String?,
    );
  }

  @override
  Future<ReportStatement> statement(
    ReportType type, {
    DateTime? from,
    DateTime? to,
    bool allLoans = false,
    ExpectedShow show = ExpectedShow.all,
  }) async => ReportsRepositoryImpl.readStatement(
    await _client.get<Map<String, dynamic>>(
      ApiEndPoint.staffReports,
      query: ReportsRepositoryImpl.statementQuery(
        type,
        from,
        to,
        allLoans,
        show,
      ),
    ),
  );

  @override
  Future<StaffCollection> cancelCollection(String id) async =>
      _collection(await _client.post(ApiEndPoint.staffCollectionCancel(id)));
}
