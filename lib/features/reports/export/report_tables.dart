import '../../../core/theme/app_theme.dart';
import '../../loans/presentation/widgets/loan_form_widgets.dart' show inr;
import '../../loans/data/models/loan_asset.dart';
import '../data/models/employee_collection_models.dart';
import '../data/models/kamai_models.dart';
import '../data/models/par_models.dart';
import '../data/models/statement_models.dart';

/// Everything one report file needs. Exactly one of [statement], [par],
/// [kamai], [employees] is set.
class ReportPdfInput {
  const ReportPdfInput({
    required this.type,
    required this.lender,
    this.lenderMobile,
    required this.generatedAt,
    this.statement,
    this.par,
    this.kamai,
    this.employees,
    this.onePerson = false,
    this.forEmployee = false,
    this.assignedToLabel,
    this.parBucket,
  });

  /// Risk only: one "Late by days" bucket ({key, label}); the file is then
  /// just that bucket's late loans (owner, 16 Dec 2026).
  final ({String key, String label})? parBucket;

  final ReportType type;

  /// The "Assigned to" filter as shown ("Sharma Motors", "AK Finance"); null = all loans.
  final String? assignedToLabel;

  /// Shown at the top ("Ramesh Traders").
  final String lender;

  /// The lender's mobile, so whoever holds the report can call (owner, 11 Dec 2026).
  final String? lenderMobile;

  /// "Ramesh Traders · Mobile: 98…" (just the name when there is no mobile).
  String get lenderLine => (lenderMobile ?? '').trim().isEmpty
      ? lender
      : '$lender · Mobile: ${lenderMobile!.trim()}';
  final DateTime generatedAt;
  final ReportStatement? statement;
  final ParReport? par;
  final KamaiReport? kamai;
  final EmployeeCollections? employees;

  /// Collection by employee: the file is of one person only.
  final bool onePerson;

  /// Downloaded by an employee: without the columns the server does not send them.
  final bool forEmployee;
}

/// One value in a report table. The type decides how PDF and Excel show it
/// (Excel keeps money, counts and dates as real numbers, so they can be added up).
sealed class ReportCell {
  const ReportCell();
}

class TextCell extends ReportCell {
  const TextCell(this.text);
  final String text;
}

/// Rupees.
class MoneyCell extends ReportCell {
  const MoneyCell(this.value);
  final double value;
}

/// A count or days.
class NumberCell extends ReportCell {
  const NumberCell(this.value);
  final int value;
}

class DateCell extends ReportCell {
  const DateCell(this.value);
  final DateTime? value;
}

/// 60 means 60%.
class PercentCell extends ReportCell {
  const PercentCell(this.value);
  final double value;
}

/// Text for the PDF (and anywhere a plain string is needed).
String cellText(ReportCell c) => switch (c) {
  TextCell(:final text) => text,
  MoneyCell(:final value) => inr(value),
  NumberCell(:final value) => '$value',
  DateCell(:final value) => value == null ? '—' : AppTheme.date(value),
  PercentCell(:final value) =>
    '${value == value.roundToDouble() ? value.toInt() : value.toStringAsFixed(1)}%',
};

/// Numbers sit on the right.
bool cellIsNumber(ReportCell c) =>
    c is MoneyCell || c is NumberCell || c is PercentCell;

class ReportSection {
  const ReportSection({
    this.heading,
    required this.headers,
    required this.rows,
    this.total,
    this.strongRows = const {},
  });

  final String? heading;
  final List<String> headers;
  final List<List<ReportCell>> rows;

  /// Bold last row; null = none.
  final List<ReportCell>? total;

  /// Data rows shown bold (subtotals), by index in [rows].
  final Set<int> strongRows;

  /// Columns that hold numbers (aligned right).
  Set<int> get numberColumns => {
    for (final r in [...rows, ?total])
      for (final (i, c) in r.indexed)
        if (cellIsNumber(c)) i,
  };
}

/// A report as plain tables: what both the PDF and the Excel file show.
class ReportTables {
  const ReportTables({
    required this.title,
    required this.period,
    required this.summary,
    this.note,
    required this.sections,
    this.landscape = false,
  });

  final String title;
  final String period;
  final List<(String, ReportCell)> summary;
  final String? note;
  final List<ReportSection> sections;

  /// Wide tables (many columns) go on a landscape PDF page.
  final bool landscape;
}

DateCell _date(Object? ymd) =>
    DateCell(ymd is String && ymd.isNotEmpty ? DateTime.parse(ymd) : null);
MoneyCell _money(Object? v) => MoneyCell(((v as num?) ?? 0).toDouble());
NumberCell _int(Object? v) => NumberCell(((v as num?) ?? 0).toInt());
TextCell _text(Object? v) => TextCell(v == null ? '' : '$v');

/// "E-rickshaw · UP 32 AB 1234" / "E-rickshaw · No. pending" / "" (older loans), from a
/// report row's purpose, purposeOther and vehicleNumber (owner, 11 Dec 2026).
String forText(Map<String, dynamic> r) {
  final p = LoanPurpose.fromJson(r['purpose']);
  final other = (r['purposeOther'] as String?) ?? '';
  final vehicle = (r['vehicleNumber'] as String?) ?? '';
  return [
    if (p != null) p == LoanPurpose.other && other.isNotEmpty ? other : p.label,
    if (vehicle.isNotEmpty) vehicle else if (p?.vehicle ?? false) 'No. pending',
  ].join(' · ');
}

ReportCell _forCell(Map<String, dynamic> r) => TextCell(forText(r));

/// "Sharma Motors", or AK Finance for the lender's own loan (owner, 16 Dec 2026).
ReportCell _assignedCell(Map<String, dynamic> r) =>
    TextCell(assignedToLabelOf(r['assignedTo'] as String?));

String kindLabel(Object? k) => switch (k) {
  'emi' => 'EMI',
  'one_time' => 'One-time',
  'byaj' => 'Byaj',
  _ => '',
};

String modeLabel(Object? m) => switch (m) {
  'upi' => 'UPI',
  'bank' => 'Bank',
  'other' => 'Other',
  _ => 'Cash',
};

String reportPeriod(ReportPdfInput input) {
  var base = _reportPeriod(input);
  final show = input.statement?.show ?? ExpectedShow.all;
  if (input.type == ReportType.expected && show != ExpectedShow.all) {
    base = '$base · ${show.label} only';
  }
  final dealer = input.assignedToLabel;
  return dealer == null ? base : '$base · Assigned to: $dealer';
}

String _reportPeriod(ReportPdfInput input) {
  final s = input.statement;
  final dates = s != null && s.from != null && s.to != null
      ? '${AppTheme.date(s.from!)} to ${AppTheme.date(s.to!)}'
      : null;
  if (s != null && s.type.hasScope) {
    final which = s.allLoans ? 'All loans (closed too)' : 'Open loans';
    return dates == null
        ? '$which · as of ${AppTheme.date(s.asOf)}'
        : '$dates · $which';
  }
  if (dates != null) return dates;
  final e = input.employees;
  if (e != null) {
    final dates = '${AppTheme.date(e.from)} to ${AppTheme.date(e.to)}';
    return input.onePerson
        ? '$dates · ${_personName(e.people.first, input)}'
        : dates;
  }
  final k = input.kamai;
  if (k != null && k.from != null && k.to != null) {
    return '${AppTheme.date(k.from!)} to ${AppTheme.date(k.to!)}';
  }
  if (k != null) {
    return k.period == KamaiPeriod.month ? 'Year ${k.year}' : 'All years';
  }
  return 'As of ${AppTheme.date(input.generatedAt)}';
}

/// The tables of any report.
ReportTables reportTables(ReportPdfInput input) {
  final tables = _allTables(input);
  return input.forEmployee ? _forEmployee(tables) : tables;
}

/// The lender's report without the dealer and the loan balance.
ReportTables _forEmployee(ReportTables t) {
  const hidden = {'Assigned to', 'Balance'};
  return ReportTables(
    title: t.title,
    period: t.period,
    landscape: t.landscape,
    note: t.note?.replaceAll(' Balance = the whole loan balance.', ''),
    summary: [
      for (final s in t.summary)
        if (s.$1 != 'Balance on these loans') s,
    ],
    sections: [
      for (final s in t.sections)
        () {
          List<T> keep<T>(List<T> row) => [
            for (final (i, c) in row.indexed)
              if (!hidden.contains(s.headers[i])) c,
          ];
          return ReportSection(
            heading: s.heading,
            headers: keep(s.headers),
            rows: [for (final r in s.rows) keep(r)],
            strongRows: s.strongRows,
            total: s.total == null ? null : keep(s.total!),
          );
        }(),
    ],
  );
}

ReportTables _allTables(ReportPdfInput input) {
  final period = reportPeriod(input);
  final title = input.type.title;
  return switch (input.type) {
    ReportType.expected => _expected(title, period, input.statement!),
    ReportType.collection => _collection(title, period, input.statement!),
    ReportType.employees => _employees(title, period, input, input.employees!),
    ReportType.lent => _lent(title, period, input.statement!),
    ReportType.overdue => _overdue(title, period, input.statement!),
    ReportType.interest ||
    ReportType.penalty => _perCustomer(title, period, input.statement!),
    ReportType.par when input.parBucket != null => _parBucket(
      input.parBucket!.label,
      period,
      input.par!,
    ),
    ReportType.par => _par(title, period, input.par!),
    ReportType.kamai => _kamai(title, period, input.kamai!),
  };
}

ReportTables _expected(String title, String period, ReportStatement s) {
  final t = s.totals;
  return ReportTables(
    title: title,
    period: period,
    landscape: true,
    summary: [
      ('EMIs', NumberCell(s.rows.length)),
      ('Due', _money(t['due'])),
      ('Paid', _money(t['paid'])),
      ('Still to collect', _money(t['left'])),
    ],
    sections: [
      ReportSection(
        headers: [
          'Due on',
          'Borrower',
          'Mobile',
          'Address',
          'Loan',
          'For',
          'Assigned to',
          'Type',
          'EMI',
          'Due',
          'Paid',
          'Left',
        ],
        rows: [
          for (final r in s.rows)
            [
              _date(r['dueOn']),
              _text(r['borrower']),
              _text(r['mobile']),
              _text(r['address']),
              _text(r['loanNumber']),
              _forCell(r),
              _assignedCell(r),
              TextCell(kindLabel(r['kind'])),
              r['kishtNo'] == null
                  ? const TextCell('Byaj')
                  : _int(r['kishtNo']),
              _money(r['due']),
              _money(r['paid']),
              _money(r['left']),
            ],
        ],
        total: [
          const TextCell('Total'),
          const TextCell(''), // Address
          const TextCell(''), // Assigned to
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''), // For
          _money(t['due']),
          _money(t['paid']),
          _money(t['left']),
        ],
      ),
    ],
  );
}

ReportTables _collection(String title, String period, ReportStatement s) {
  final t = s.totals;
  final byMode = Map<String, dynamic>.from(t['byMode'] as Map? ?? const {});
  return ReportTables(
    title: title,
    period: period,
    landscape: true,
    summary: [
      ('Payments', _int(t['count'])),
      ('Received', _money(t['amount'])),
      ('Principal back', _money(t['principal'])),
      ('Interest', _money(t['interest'])),
      (
        'Penalty + charges',
        MoneyCell(
          (((t['penalty'] as num?) ?? 0) + ((t['charges'] as num?) ?? 0))
              .toDouble(),
        ),
      ),
    ],
    note: byMode.isEmpty
        ? null
        : 'By mode: ${byMode.entries.map((e) => '${modeLabel(e.key)} ${inr((e.value as num?) ?? 0)}').join('  ·  ')}',
    sections: [
      ReportSection(
        headers: [
          'Date',
          'Borrower',
          'Mobile',
          'Address',
          'Loan',
          'For',
          'Assigned to',
          'Mode',
          'Received',
          'Principal',
          'Interest',
          'Penalty',
          'Charges',
          'Discount',
        ],
        rows: [
          for (final r in s.rows)
            [
              _date(r['date']),
              _text(r['borrower']),
              _text(r['mobile']),
              _text(r['address']),
              _text(r['loanNumber']),
              _forCell(r),
              _assignedCell(r),
              TextCell(modeLabel(r['mode'])),
              _money(r['amount']),
              _money(r['principal']),
              _money(r['interest']),
              _money(r['penalty']),
              _money(r['charges']),
              _money(r['discount']),
            ],
        ],
        total: [
          const TextCell('Total'),
          const TextCell(''), // Address
          const TextCell(''), // Assigned to
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          _money(t['amount']),
          _money(t['principal']),
          _money(t['interest']),
          _money(t['penalty']),
          _money(t['charges']),
          _money(t['discount']),
        ],
      ),
    ],
  );
}

String _personName(PersonCollections p, ReportPdfInput input) =>
    p.id == null ? input.lender : p.name ?? '';

/// Totals per person, then every payment; what is not on a loan stays in
/// tables of its own, so it is never added to the money received.
ReportTables _employees(
  String title,
  String period,
  ReportPdfInput input,
  EmployeeCollections e,
) {
  const modes = ['cash', 'upi', 'bank', 'other'];
  List<ReportCell> person(PersonCollections p, String name) => [
    TextCell(name),
    NumberCell(p.received.count),
    MoneyCell(p.received.amount),
    for (final m in modes) MoneyCell(p.byMode[m] ?? 0),
    MoneyCell(p.waiting.amount),
    MoneyCell(p.rejected.amount),
  ];
  ReportSection payments(CollectedStatus status) {
    final rows = e.rows.where((r) => r.status == status).toList();
    final reasons = status == CollectedStatus.rejected;
    final total = rows.fold<int>(0, (t, r) => t + (r.amount * 100).round());
    return ReportSection(
      heading: status.label,
      headers: [
        'Date',
        'Collected by',
        'Borrower',
        'Mobile',
        'Loan',
        'For',
        'Mode',
        'Receipt',
        if (reasons) 'Reason',
        'Amount',
      ],
      rows: [
        for (final r in rows)
          [
            DateCell(r.date),
            TextCell(
              r.employeeId == null ? input.lender : r.employeeName ?? '',
            ),
            TextCell(r.borrower),
            TextCell(r.mobile),
            TextCell(r.loanNumber),
            TextCell(r.purposeLabel),
            TextCell(modeLabel(r.mode)),
            TextCell(r.receiptNo ?? ''),
            if (reasons) TextCell(r.reason ?? ''),
            MoneyCell(r.amount),
          ],
      ],
      total: [
        const TextCell('Total'),
        for (var i = 0; i < (reasons ? 8 : 7); i++) const TextCell(''),
        MoneyCell(total / 100),
      ],
    );
  }

  final t = e.totals;
  return ReportTables(
    title: title,
    period: period,
    landscape: true,
    summary: [
      ('Payments', NumberCell(t.received.count)),
      ('Received', MoneyCell(t.received.amount)),
      ('Waiting for approval', MoneyCell(t.waiting.amount)),
      ('Rejected', MoneyCell(t.rejected.amount)),
    ],
    note: 'By the day the money was collected. Received = saved on loans; waiting and rejected are not part of it.',
    sections: [
      ReportSection(
        headers: [
          'Collected by',
          'Payments',
          'Received',
          for (final m in modes) modeLabel(m),
          'Waiting',
          'Rejected',
        ],
        rows: [for (final p in e.people) person(p, _personName(p, input))],
        total: input.onePerson ? null : person(t, 'Total'),
      ),
      payments(CollectedStatus.received),
      if (t.waiting.count > 0) payments(CollectedStatus.waiting),
      if (t.rejected.count > 0) payments(CollectedStatus.rejected),
    ],
  );
}

ReportTables _lent(String title, String period, ReportStatement s) {
  final t = s.totals;
  return ReportTables(
    title: title,
    period: period,
    landscape: true,
    summary: [
      ('Loans given', _int(t['count'])),
      ('Loan amount', _money(t['principal'])),
      (
        'Kept at payout',
        MoneyCell(
          (((t['charges'] as num?) ?? 0) +
                  ((t['upfrontInterest'] as num?) ?? 0))
              .toDouble(),
        ),
      ),
      ('Handed over', _money(t['payout'])),
    ],
    sections: [
      ReportSection(
        headers: [
          'Date',
          'Borrower',
          'Mobile',
          'Address',
          'Loan',
          'For',
          'Assigned to',
          'Type',
          'Status',
          'Amount',
          'Charges',
          'Upfront interest',
          'Handed over',
        ],
        rows: [
          for (final r in s.rows)
            [
              _date(r['date']),
              _text(r['borrower']),
              _text(r['mobile']),
              _text(r['address']),
              _text(r['loanNumber']),
              _forCell(r),
              _assignedCell(r),
              TextCell(kindLabel(r['kind'])),
              TextCell(r['status'] == 'closed' ? 'Closed' : 'Open'),
              _money(r['principal']),
              _money(r['charges']),
              _money(r['upfrontInterest']),
              _money(r['payout']),
            ],
        ],
        total: [
          const TextCell('Total'),
          const TextCell(''), // Address
          const TextCell(''), // Assigned to
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          _money(t['principal']),
          _money(t['charges']),
          _money(t['upfrontInterest']),
          _money(t['payout']),
        ],
      ),
    ],
  );
}

ReportTables _overdue(String title, String period, ReportStatement s) {
  final t = s.totals;
  return ReportTables(
    title: title,
    period: period,
    landscape: true,
    note: s.from != null
        ? 'Only EMIs due in this time that are late and unpaid today. Balance = the whole loan balance.'
        : null,
    summary: [
      ('Late loans', _int(t['count'])),
      ('Late amount', _money(t['overdue'])),
      ('Balance on these loans', _money(t['balance'])),
    ],
    sections: [
      ReportSection(
        headers: [
          'Borrower',
          'Mobile',
          'Address',
          'Loan',
          'For',
          'Assigned to',
          'Type',
          'Late since',
          'Days late',
          'EMIs late',
          'Late amount',
          'Balance',
        ],
        rows: [
          for (final r in s.rows)
            [
              _text(r['borrower']),
              _text(r['mobile']),
              _text(r['address']),
              _text(r['loanNumber']),
              _forCell(r),
              _assignedCell(r),
              TextCell(kindLabel(r['kind'])),
              _date(r['lateSince']),
              _int(r['days']),
              _int(r['lateCount']),
              _money(r['overdue']),
              _money(r['balance']),
            ],
        ],
        total: [
          const TextCell('Total'),
          const TextCell(''), // Address
          const TextCell(''), // Assigned to
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          _money(t['overdue']),
          _money(t['balance']),
        ],
      ),
    ],
  );
}

ReportTables _par(String title, String period, ParReport p) => ReportTables(
  title: title,
  period: period,
  summary: [
    ('Loan book (still owed)', MoneyCell(p.bookAmount)),
    ('Open loans', NumberCell(p.bookCount)),
    for (final l in p.levels) ('PAR ${l.days}+', PercentCell(l.percent)),
  ],
  note: 'PAR N+ = balance of loans N or more days late ÷ loan book. The whole balance of a late loan counts.',
  sections: [
    ReportSection(
      // No heading: its first column already says PAR 1+ / 30+ / 90+.
      headers: ['PAR', 'Loans', 'Balance at risk', '% of book'],
      rows: [
        for (final l in p.levels)
          [
            TextCell('PAR ${l.days}+'),
            NumberCell(l.count),
            MoneyCell(l.amount),
            PercentCell(l.percent),
          ],
      ],
    ),
    ReportSection(
      heading: 'Late by days',
      headers: ['Days late', 'Loans', 'Late amount', 'Balance', '% of book'],
      rows: [
        for (final b in p.buckets)
          [
            TextCell(b.label),
            NumberCell(b.count),
            MoneyCell(b.overdueAmount),
            MoneyCell(b.balance),
            PercentCell(b.percent),
          ],
      ],
    ),
    _lateLoans(p.items, heading: 'Late loans'),
  ],
);

/// Late loans of the risk report: one row per loan (borrower, address, for,
/// assigned to, days late, amounts).
ReportSection _lateLoans(List<ParItem> items, {String? heading}) =>
    ReportSection(
      heading: heading,
      headers: [
        'Borrower',
        'Mobile',
        'Address',
        'Loan',
        'For',
        'Assigned to',
        'Days late',
        'Late amount',
        'Balance',
      ],
      rows: [
        for (final i in items)
          [
            TextCell(i.loan.borrowerName ?? ''),
            TextCell(i.loan.borrowerMobile ?? ''),
            TextCell(i.loan.borrowerAddress ?? ''),
            TextCell(i.loan.loanNumber ?? ''),
            TextCell(i.loan.purposeLine ?? ''),
            TextCell(i.loan.assignedToLabel),
            NumberCell(i.days),
            MoneyCell(i.overdueAmount),
            MoneyCell(i.balance),
          ],
      ],
    );

/// One "Late by days" bucket as its own file: a short summary and its loans.
ReportTables _parBucket(String bucketLabel, String period, ParReport p) {
  final late = p.items.fold<double>(0, (t, i) => t + i.overdueAmount);
  final balance = p.items.fold<double>(0, (t, i) => t + i.balance);
  return ReportTables(
    title: 'Late loans · $bucketLabel',
    period: period,
    landscape: true,
    summary: [
      ('Loans', NumberCell(p.items.length)),
      ('Late amount', MoneyCell(late)),
      ('Balance on these loans', MoneyCell(balance)),
    ],
    sections: [_lateLoans(p.items)],
  );
}

ReportTables _kamai(String title, String period, KamaiReport k) {
  final t = k.total;
  return ReportTables(
    title: title,
    period: period,
    summary: [
      ('Profit', MoneyCell(t.total)),
      ('Interest / byaj', MoneyCell(t.interest)),
      ('Charges', MoneyCell(t.charges)),
      ('Penalty', MoneyCell(t.penalty)),
    ],
    note: 'Counted on the day the money came in. Principal coming back, discounts and waivers are not profit.',
    sections: [
      ReportSection(
        headers: [
          k.period == KamaiPeriod.month ? 'Month' : 'Year',
          'Interest / byaj',
          'Charges',
          'Penalty',
          'Profit',
          'Expected',
        ],
        rows: [
          for (final b in k.bars)
            [
              TextCell(
                b.key.length == 7 ? '${b.label} ${b.from.year}' : b.label,
              ),
              MoneyCell(b.interest),
              MoneyCell(b.charges),
              MoneyCell(b.penalty),
              MoneyCell(b.total),
              b.expected == null ? const TextCell('') : MoneyCell(b.expected!),
            ],
        ],
        total: [
          const TextCell('Total'),
          MoneyCell(t.interest),
          MoneyCell(t.charges),
          MoneyCell(t.penalty),
          MoneyCell(t.total),
          const TextCell(''),
        ],
      ),
    ],
  );
}

/// Interest or penalty per customer: one row per loan, a bold subtotal under each customer
/// with more than one loan, and the grand total.
ReportTables _perCustomer(String title, String period, ReportStatement s) {
  final t = s.totals;
  final what = s.type == ReportType.interest ? 'Interest' : 'Penalty';
  final rows = <List<ReportCell>>[];
  final strong = <int>{};
  var ci = 0;
  for (var i = 0; i < s.rows.length; i++) {
    final r = s.rows[i];
    rows.add([
      _text(r['borrower']),
      _text(r['mobile']),
      _text(r['address']),
      _text(r['loanNumber']),
      _forCell(r),
      _assignedCell(r),
      TextCell(r['status'] == 'closed' ? 'Closed' : 'Open'),
      _money(r['total']),
      _money(r['paid']),
      _money(r['waived']),
      _money(r['left']),
    ]);
    final lastOfCustomer =
        i == s.rows.length - 1 ||
        s.rows[i + 1]['borrowerId'] != r['borrowerId'];
    if (lastOfCustomer) {
      final c = ci < s.customers.length ? s.customers[ci] : null;
      ci++;
      if (c != null && ((c['loans'] as num?) ?? 0) > 1) {
        strong.add(rows.length);
        rows.add([
          TextCell('Subtotal · ${c['borrower']}'),
          const TextCell(''), // Mobile
          const TextCell(''), // Address
          TextCell('${c['loans']} loans'),
          const TextCell(''), // For
          const TextCell(''), // Assigned to
          const TextCell(''), // Status
          _money(c['total']),
          _money(c['paid']),
          _money(c['waived']),
          _money(c['left']),
        ]);
      }
    }
  }
  return ReportTables(
    title: title,
    period: period,
    landscape: true,
    summary: [
      ('Customers', _int(t['customers'])),
      ('Loans', _int(t['loans'])),
      ('$what total', _money(t['total'])),
      ('Paid', _money(t['paid'])),
      ('Waived', _money(t['waived'])),
      ('$what left', _money(t['left'])),
    ],
    note: s.from != null
        ? (s.type == ReportType.interest
              ? 'Only EMIs due in this time (byaj: months due in this time). Interest taken at the loan date counts on the loan date.'
              : 'Only EMIs due in this time. Byaj loans: automatic late penalty of the months due in this time; penalty added by hand shows in All time.')
        : s.type == ReportType.interest
        ? 'Total = interest of the loan as scheduled (byaj: counted up to today). Waived = interest let go when settling early.'
        : 'Penalty is kept apart from the EMIs. Total = automatic late penalty + penalty added by hand.',
    sections: [
      ReportSection(
        headers: [
          'Customer',
          'Mobile',
          'Address',
          'Loan',
          'For',
          'Assigned to',
          'Status',
          'Total',
          'Paid',
          'Waived',
          'Left',
        ],
        rows: rows,
        strongRows: strong,
        total: [
          const TextCell('Total'),
          const TextCell(''), // Address
          const TextCell(''), // Assigned to
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          const TextCell(''),
          _money(t['total']),
          _money(t['paid']),
          _money(t['waived']),
          _money(t['left']),
        ],
      ),
    ],
  );
}
