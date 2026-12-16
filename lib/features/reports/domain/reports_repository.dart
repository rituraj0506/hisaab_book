import '../data/models/kamai_models.dart';
import '../data/models/monthly_models.dart';
import '../data/models/par_models.dart';
import '../data/models/statement_models.dart';

abstract class ReportsRepository {
  /// Kamai bars: 12 months of [year] (default this year), or one per year.
  Future<KamaiReport> kamai({required KamaiPeriod period, int? year});

  /// Graphs page: money in during [month] (any day of it), split for the pie.
  Future<MonthlyReport> monthly(DateTime month);

  /// Portfolio at Risk. [bucket] / [search] narrow only the list of loans.
  /// [assignedTo] ("self" or a dealer name) narrows the whole report.
  Future<ParReport> par({
    String? bucket,
    String search = '',
    String? assignedTo,
  });

  /// Rows for a report PDF ([from] / [to] for expected, collection and lent).
  Future<ReportStatement> statement(
    ReportType type, {
    DateTime? from,
    DateTime? to,
    bool allLoans = false,
    String? assignedTo,
  });

  /// Dealer names already used on loans ("Assigned to"), A–Z.
  Future<List<String>> dealers();
}
