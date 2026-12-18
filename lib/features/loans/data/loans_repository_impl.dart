import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../domain/loans_repository.dart';
import 'models/loan_draft.dart';
import 'models/loan_preview.dart';

class LoansRepositoryImpl implements LoansRepository {
  LoansRepositoryImpl(this._client);

  final DioClient _client;

  // Real loans always use the real API (never mock data): it is money.

  @override
  Future<LoanPage> listLoans({
    LoanStatus? status,
    String? borrowerId,
    String? search,
    String? cursor,
    int limit = 20,
    bool numberPending = false,
    String? assignedTo,
  }) async {
    final query = search?.trim();
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.loans,
      query: {
        'limit': limit,
        'status': ?status?.name,
        'borrowerId': ?borrowerId,
        if (query != null && query.isNotEmpty) 'search': query,
        'cursor': ?cursor,
        if (numberPending) 'numberPending': 'true',
        'assignedTo': ?assignedTo,
      },
    );
    final data = body['data'] as Map<String, dynamic>;
    return LoanPage([
      for (final item in data['items'] as List)
        LoanPreview.fromJson(item as Map<String, dynamic>),
    ], data['nextCursor'] as String?);
  }

  @override
  Future<Map<LoanStatus, int>> loanCounts() async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.loanCounts,
    );
    final counts =
        (body['data'] as Map<String, dynamic>)['counts']
            as Map<String, dynamic>;
    return {
      for (final s in LoanStatus.values)
        s: (counts[s.name] as num?)?.toInt() ?? 0,
    };
  }

  @override
  Future<int> numberPendingCount() async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.loanCounts,
    );
    return ((body['data'] as Map<String, dynamic>)['numberPending'] as num?)
            ?.toInt() ??
        0;
  }

  @override
  Future<LoanPreview> updateAsset(
    String id,
    Map<String, dynamic> changes,
  ) async => _loanFrom(await _client.patch(ApiEndPoint.loanAsset(id), data: changes));

  @override
  Future<LoanPreview> getLoanDetails(String id) async =>
      _loanFrom(await _client.get(ApiEndPoint.loan(id)));

  @override
  Future<LoanPreview> previewLoan(LoanDraft draft) async => _loanFrom(
    await _client.post(ApiEndPoint.loanPreview, data: draft.toJson()),
  );

  @override
  Future<LoanPreview> createLoan(
    LoanDraft draft, {
    required String idempotencyKey,
  }) async => _loanFrom(
    await _client.post(
      ApiEndPoint.loans,
      data: draft.toJson(),
      headers: {'Idempotency-Key': idempotencyKey},
    ),
  );

  @override
  Future<LoanPreview> correctLoan(String loanId, LoanDraft draft) async =>
      _loanFrom(await _client.put(ApiEndPoint.loan(loanId), data: draft.toJson()));

  @override
  Future<String> nextLoanNumber() async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.loanNextNumber,
    );
    return (body['data'] as Map<String, dynamic>)['loanNumber'] as String;
  }

  /// The loan in an answer, with the answer's warnings (e.g. the same vehicle
  /// number on another open loan) attached.
  LoanPreview _loanFrom(dynamic body) {
    final data = (body as Map<String, dynamic>)['data'] as Map<String, dynamic>;
    return LoanPreview.fromJson({
      ...data['loan'] as Map<String, dynamic>,
      'warnings': ?data['warnings'],
    });
  }
}
