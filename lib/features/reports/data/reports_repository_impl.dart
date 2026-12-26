import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../domain/reports_repository.dart';
import 'models/employee_collection_models.dart';
import 'models/kamai_models.dart';
import '../../loans/data/models/loan_draft.dart';
import 'models/monthly_models.dart';
import 'models/par_models.dart';
import 'models/statement_models.dart';

/// Always the real API: these are money numbers.
class ReportsRepositoryImpl implements ReportsRepository {
  ReportsRepositoryImpl(this._client);

  final DioClient _client;

  @override
  Future<MonthlyReport> monthly(DateTime month) async {
    final ym = '${month.year}-${month.month.toString().padLeft(2, '0')}';
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.reportMonthly,
      query: {'month': ym},
    );
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final monthly = data['monthly'];
    if (monthly is! Map<String, dynamic>) {
      throw ApiException('Could not read the graph. Try again.');
    }
    return MonthlyReport.fromJson(monthly);
  }

  @override
  Future<KamaiReport> kamai({
    required KamaiPeriod period,
    int? year,
    DateTime? from,
    DateTime? to,
    String? assignedTo,
  }) async {
    final range = from != null && to != null;
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.reportKamai,
      query: {
        'period': period.name,
        if (!range && year != null && period == KamaiPeriod.month) 'year': year,
        if (range) 'from': LoanDraft.ymd(from),
        if (range) 'to': LoanDraft.ymd(to),
        'assignedTo': ?assignedTo,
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
  Future<ParReport> par({
    String? bucket,
    String search = '',
    String? assignedTo,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.reportPar,
      query: {
        'bucket': ?bucket,
        'assignedTo': ?assignedTo,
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
    bool allLoans = false,
    String? assignedTo,
    ExpectedShow show = ExpectedShow.all,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.reportStatement,
      query: {
        ...statementQuery(type, from, to, allLoans, show),
        'assignedTo': ?assignedTo,
      },
    );
    return readStatement(body);
  }

  /// Shared with the employee's reports (StaffRepositoryImpl).
  static Map<String, dynamic> statementQuery(
    ReportType type,
    DateTime? from,
    DateTime? to,
    bool allLoans,
    ExpectedShow show,
  ) => {
    'type': type.api,
    if ((type.needsRange || type.timeOptional) &&
        from != null &&
        to != null) ...{
      'from': LoanDraft.ymd(from),
      'to': LoanDraft.ymd(to),
    },
    if (type.hasScope) 'scope': allLoans ? 'all' : 'open',
    if (type == ReportType.expected && show != ExpectedShow.all)
      'show': show.name,
  };

  static ReportStatement readStatement(Map<String, dynamic> body) {
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final statement = data['statement'];
    if (statement is! Map<String, dynamic>) {
      throw ApiException('Could not read the report. Try again.');
    }
    return ReportStatement.fromJson(statement);
  }

  @override
  Future<EmployeeCollections> employeeCollections({
    required DateTime from,
    required DateTime to,
    String? who,
  }) async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.reportEmployees,
      query: {
        'from': LoanDraft.ymd(from),
        'to': LoanDraft.ymd(to),
        'who': ?who,
      },
    );
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    final report = data['report'];
    if (report is! Map<String, dynamic>) {
      throw ApiException('Could not read the report. Try again.');
    }
    return EmployeeCollections.fromJson(report);
  }

  @override
  Future<List<String>> dealers() async {
    final body = await _client.get<Map<String, dynamic>>(
      ApiEndPoint.loanDealers,
    );
    final data = body['data'] as Map<String, dynamic>? ?? const {};
    return [
      for (final d in (data['dealers'] as List? ?? const []))
        if (d is Map && d['name'] is String) d['name'] as String,
    ];
  }
}
