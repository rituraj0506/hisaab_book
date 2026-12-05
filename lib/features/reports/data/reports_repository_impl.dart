import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../domain/reports_repository.dart';
import 'models/kamai_models.dart';
import '../../loans/data/models/loan_draft.dart';
import 'models/par_models.dart';
import 'models/statement_models.dart';

/// Always the real API: these are money numbers.
class ReportsRepositoryImpl implements ReportsRepository {
  ReportsRepositoryImpl(this._client);

  final DioClient _client;

  @override
  Future<KamaiReport> kamai({required KamaiPeriod period, int? year}) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.reportKamai,
      query: {
        'period': period.name,
        if (year != null && period == KamaiPeriod.month) 'year': year,
      },
    );
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final kamai = data['kamai'];
    if (kamai is! Map<String, dynamic>) {
      throw ApiException(
        'Could not read the profit report. Pull down to try again.',
      );
    }
    return KamaiReport.fromJson(kamai);
  }

  @override
  Future<ParReport> par({String? bucket, String search = ''}) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.reportPar,
      query: {
        'bucket': ?bucket,
        if (search.trim().isNotEmpty) 'search': search.trim(),
      },
    );
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final par = data['par'];
    if (par is! Map<String, dynamic>) {
      throw ApiException(
        'Could not read the risk report. Pull down to try again.',
      );
    }
    return ParReport.fromJson(par);
  }

  @override
  Future<ReportStatement> statement(
    ReportType type, {
    DateTime? from,
    DateTime? to,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.reportStatement,
      query: {
        'type': type.api,
        if (type.needsRange && from != null) 'from': LoanDraft.ymd(from),
        if (type.needsRange && to != null) 'to': LoanDraft.ymd(to),
      },
    );
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final statement = data['statement'];
    if (statement is! Map<String, dynamic>) {
      throw ApiException('Could not read the report. Try again.');
    }
    return ReportStatement.fromJson(statement);
  }
}
