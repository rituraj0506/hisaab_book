import 'package:equatable/equatable.dart';

import '../../../loans/data/models/loan_draft.dart';
import '../../../loans/data/models/loan_preview.dart';

double _num(Object? v) => (v as num?)?.toDouble() ?? 0;
int _int(Object? v) => (v as num?)?.toInt() ?? 0;
DateTime? _date(Object? v) => v is String ? DateTime.tryParse(v) : null;

/// Collections by date (client requirement #2, 11 Dec 2026).
enum DuesMode {
  /// Still to collect on the chosen date(s), with a Collect button.
  collect('collect'),

  /// Due on the chosen date(s) and still unpaid today.
  overdue('overdue');

  const DuesMode(this.api);
  final String api;
}

/// How the dates were chosen (the chips on top).
enum DuesPreset { today, allLate, nextWeek, thisMonth, date, range }

/// The dates asked for. [from] null = no start (every late kisht).
class DuesDates extends Equatable {
  const DuesDates(this.preset, this.from, this.to);

  final DuesPreset preset;
  final DateTime? from;
  final DateTime? to;

  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  /// The dates of a preset on [today] (date / range are chosen with a picker).
  factory DuesDates.of(DuesPreset preset, DateTime today) {
    final t = _day(today);
    return switch (preset) {
      DuesPreset.today => DuesDates(preset, t, t),
      DuesPreset.allLate => DuesDates(preset, null, t.subtract(const Duration(days: 1))),
      DuesPreset.nextWeek => DuesDates(preset, t.add(const Duration(days: 1)), t.add(const Duration(days: 7))),
      DuesPreset.thisMonth => DuesDates(preset, DateTime(t.year, t.month), DateTime(t.year, t.month + 1, 0)),
      DuesPreset.date || DuesPreset.range => DuesDates(preset, t, t),
    };
  }

  /// "02/12/2026", "01/12/2026 – 31/12/2026", "Till 10/12/2026".
  String get text {
    String d(DateTime x) =>
        '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}/${x.year}';
    if (from == null) return to == null ? 'All' : 'Till ${d(to!)}';
    if (to == null || _day(from!) == _day(to!)) return d(from!);
    return '${d(from!)} – ${d(to!)}';
  }

  @override
  List<Object?> get props => [preset, from, to];
}

/// One kisht (or byaj month) of a loan in the chosen dates, with what is left.
class DueKisht extends Equatable {
  const DueKisht({this.no, required this.dueOn, required this.left, this.late = false});

  factory DueKisht.fromJson(Map<String, dynamic> j) => DueKisht(
    no: (j['no'] as num?)?.toInt(),
    dueOn: _date(j['dueOn']) ?? DateTime.now(),
    left: _num(j['left']),
    late: j['late'] == true,
  );

  final int? no;
  final DateTime dueOn;
  final double left;
  final bool late;

  @override
  List<Object?> get props => [no, dueOn, left, late];
}

/// One loan on the list: its kishte in the dates and the amount left.
class DueItem extends Equatable {
  const DueItem({
    required this.loan,
    required this.kishte,
    required this.firstDueOn,
    this.daysLate = 0,
    required this.amount,
  });

  factory DueItem.fromJson(Map<String, dynamic> j) => DueItem(
    loan: LoanPreview.fromJson(j['loan'] as Map<String, dynamic>),
    kishte: [
      for (final k in (j['kishte'] as List? ?? const []))
        DueKisht.fromJson(k as Map<String, dynamic>),
    ],
    firstDueOn: _date(j['firstDueOn']) ?? DateTime.now(),
    daysLate: _int(j['daysLate']),
    amount: _num(j['amount']),
  );

  final LoanPreview loan;
  final List<DueKisht> kishte;
  final DateTime firstDueOn;
  final int daysLate;
  final double amount;

  @override
  List<Object?> get props => [loan, kishte, firstDueOn, daysLate, amount];
}

class DuesData extends Equatable {
  const DuesData({
    required this.mode,
    this.from,
    this.to,
    this.loans = 0,
    this.kishteCount = 0,
    this.total = 0,
    this.items = const [],
    this.nextCursor,
  });

  factory DuesData.fromJson(Map<String, dynamic> j) {
    final t = j['total'] as Map<String, dynamic>? ?? const {};
    return DuesData(
      mode: j['mode'] == 'overdue' ? DuesMode.overdue : DuesMode.collect,
      from: _date(j['from']),
      to: _date(j['to']),
      loans: _int(t['loans']),
      kishteCount: _int(t['kishte']),
      total: _num(t['amount']),
      items: [
        for (final i in (j['items'] as List? ?? const []))
          DueItem.fromJson(i as Map<String, dynamic>),
      ],
      nextCursor: j['nextCursor'] as String?,
    );
  }

  final DuesMode mode;
  final DateTime? from;
  final DateTime? to;

  /// For all pages (after search).
  final int loans;
  final int kishteCount;
  final double total;
  final List<DueItem> items;
  final String? nextCursor;

  /// This page followed by the next one (totals stay those of the first answer).
  DuesData followedBy(DuesData next) => DuesData(
    mode: mode,
    from: from,
    to: to,
    loans: loans,
    kishteCount: kishteCount,
    total: total,
    items: [...items, ...next.items],
    nextCursor: next.nextCursor,
  );

  @override
  List<Object?> get props => [mode, from, to, loans, kishteCount, total, items, nextCursor];
}

/// Query values for the server ("YYYY-MM-DD").
String duesYmd(DateTime d) => LoanDraft.ymd(d);
