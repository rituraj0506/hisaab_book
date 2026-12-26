// Step 9 (Flutter) — Kamai on the Reports tab: model, HTTP, totals, chart, breakup, year switch.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/reports/data/models/employee_collection_models.dart';
import 'package:hisabbook/features/reports/data/models/kamai_models.dart';
import 'package:hisabbook/features/reports/data/models/monthly_models.dart';
import 'package:hisabbook/features/reports/data/models/par_models.dart';
import 'package:hisabbook/features/reports/data/models/statement_models.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/presentation/cubits/reports_cubit.dart';
import 'package:hisabbook/features/reports/presentation/pages/reports_page.dart';

import 'helpers/fake_adapter.dart';
import 'loan_view_test.dart' show savedJson;

const _months = [
  'Jan',
  'Feb',
  'Mar',
  'Apr',
  'May',
  'Jun',
  'Jul',
  'Aug',
  'Sep',
  'Oct',
  'Nov',
  'Dec',
];

Map<String, dynamic> barJson(
  String key,
  String label, {
  double interest = 0,
  double charges = 0,
  double penalty = 0,
  bool current = false,
  double? expected,
}) => {
  'key': key,
  'label': label,
  'from': key.length == 7 ? '$key-01' : '$key-01-01',
  'to': key.length == 7 ? '$key-28' : '$key-12-31',
  'current': current,
  'future': false,
  'interest': interest,
  'charges': charges,
  'penalty': penalty,
  'total': interest + charges + penalty,
  'expected': expected,
};

Map<String, dynamic> monthJson(int year, {bool empty = false}) {
  final bars = [
    for (var m = 1; m <= 12; m++)
      barJson(
        '$year-${m.toString().padLeft(2, '0')}',
        _months[m - 1],
        charges: !empty && m == 1 ? 2500 : 0,
        interest: !empty && m >= 2 && m <= 4 ? 1500 : 0,
        penalty: !empty && m == 4 ? 500 : 0,
        current: year == 2027 && m == 4,
        expected: year == 2027 && m == 4 ? 4100 : null,
      ),
  ];
  return {
    'asOf': '2027-04-20',
    'period': 'month',
    'year': year,
    'years': {'first': 2026, 'last': 2027},
    'bars': bars,
    'total': empty
        ? {'interest': 0, 'charges': 0, 'penalty': 0, 'total': 0}
        : {'interest': 4500, 'charges': 2500, 'penalty': 500, 'total': 7500},
  };
}

Map<String, dynamic> yearJson() => {
  'asOf': '2027-04-20',
  'period': 'year',
  'year': null,
  'years': {'first': 2026, 'last': 2027},
  'bars': [
    barJson('2026', '2026', interest: 900),
    barJson('2027', '2027', interest: 4500, current: true, expected: 7100),
  ],
  'total': {'interest': 5400, 'charges': 0, 'penalty': 0, 'total': 5400},
};

/// Section 3.10 example book: 60% / 30% / 10%.
Map<String, dynamic> parJson({String? bucket, String search = ''}) {
  Map<String, dynamic> item(
    String id,
    String name,
    int days,
    String b,
    double balance,
  ) => {
    'loan': savedJson(
      id: id,
      name: name,
      number: 'Loan-$id',
      overdueCount: days > 0 ? 2 : 0,
      overdueAmount: days > 0 ? balance / 2 : 0,
      daysOverdue: days,
    ),
    'days': days,
    'bucket': b,
    'overdueAmount': days > 0 ? balance / 2 : 0,
    'balance': balance,
  };
  final all = [
    item('4', 'Dinesh', 100, '91-180', 110000),
    item('3', 'Mahesh', 45, '31-60', 220000),
    item('2', 'Suresh', 10, '1-30', 330000),
    item('1', 'Ramesh', 0, 'current', 440000),
  ];
  return {
    'asOf': '2027-04-20',
    'loanBook': {'amount': 1100000, 'count': 4},
    'par': [
      {'days': 1, 'count': 3, 'amount': 660000, 'percent': 60},
      {'days': 30, 'count': 2, 'amount': 330000, 'percent': 30},
      {'days': 90, 'count': 1, 'amount': 110000, 'percent': 10},
    ],
    'buckets': [
      {
        'key': 'current',
        'label': 'Not late',
        'count': 1,
        'overdueAmount': 0,
        'balance': 440000,
        'percent': 40,
      },
      {
        'key': '1-30',
        'label': '1–30 days',
        'count': 1,
        'overdueAmount': 165000,
        'balance': 330000,
        'percent': 30,
      },
      {
        'key': '31-60',
        'label': '31–60 days',
        'count': 1,
        'overdueAmount': 110000,
        'balance': 220000,
        'percent': 20,
      },
      {
        'key': '61-90',
        'label': '61–90 days',
        'count': 0,
        'overdueAmount': 0,
        'balance': 0,
        'percent': 0,
      },
      {
        'key': '91-180',
        'label': '91–180 days',
        'count': 1,
        'overdueAmount': 55000,
        'balance': 110000,
        'percent': 10,
      },
      {
        'key': '180+',
        'label': '180+ days',
        'count': 0,
        'overdueAmount': 0,
        'balance': 0,
        'percent': 0,
      },
    ],
    'bucket': bucket,
    'items': all
        .where(
          (i) =>
              bucket == null ? (i['days'] as int) > 0 : i['bucket'] == bucket,
        )
        .where(
          (i) =>
              search.isEmpty ||
              ((i['loan'] as Map)['borrower']['name'] as String)
                  .toLowerCase()
                  .contains(search.toLowerCase()),
        )
        .toList(),
  };
}

/// A small statement of each type, like the server sends.
Map<String, dynamic> sampleStatementJson(ReportType type, {int rows = 2}) {
  final range = type == ReportType.overdue
      ? {'from': null, 'to': null}
      : {'from': '2027-01-01', 'to': '2027-01-31'};
  List<Map<String, dynamic>> many(Map<String, dynamic> Function(int i) row) => [
    for (var i = 0; i < rows; i++) row(i),
  ];
  final (list, totals) = switch (type) {
    ReportType.expected => (
      many(
        (i) => {
          'loanId': 'l$i',
          'loanNumber': 'Loan-$i',
          'borrower': 'Sandeep',
          'mobile': '9876543210',
          'kind': 'emi',
          'dueOn': '2027-01-10',
          'kishtNo': i + 1,
          'due': 9833.33,
          'paid': 5000,
          'left': 4833.33,
        },
      ),
      {'due': 9833.33 * rows, 'paid': 5000.0 * rows, 'left': 4833.33 * rows},
    ),
    ReportType.collection => (
      many(
        (i) => {
          'date': '2027-01-10',
          'loanNumber': 'Loan-$i',
          'borrower': 'Amit',
          'mobile': '',
          'mode': 'upi',
          'amount': 9833.33,
          'principal': 8333.33,
          'interest': 1500,
          'penalty': 0,
          'charges': 0,
          'discount': 0,
        },
      ),
      {
        'count': rows,
        'amount': 9833.33 * rows,
        'principal': 8333.33 * rows,
        'interest': 1500.0 * rows,
        'penalty': 0,
        'charges': 0,
        'discount': 0,
        'byMode': {'upi': 9833.33 * rows},
      },
    ),
    ReportType.lent => (
      many(
        (i) => {
          'date': '2027-01-03',
          'loanNumber': 'Loan-$i',
          'borrower': 'Priya',
          'mobile': '',
          'kind': 'one_time',
          'status': 'active',
          'principal': 100000,
          'charges': 2500,
          'upfrontInterest': 0,
          'payout': 97500,
        },
      ),
      {
        'count': rows,
        'principal': 100000.0 * rows,
        'charges': 2500.0 * rows,
        'upfrontInterest': 0,
        'payout': 97500.0 * rows,
      },
    ),
    _ => (
      many(
        (i) => {
          'loanNumber': 'Loan-$i',
          'borrower': 'Dinesh',
          'mobile': '',
          'kind': 'emi',
          'lateSince': '2026-12-01',
          'days': 35,
          'lateCount': 2,
          'overdue': 2200,
          'balance': 11000,
        },
      ),
      {'count': rows, 'overdue': 2200.0 * rows, 'balance': 11000.0 * rows},
    ),
  };
  if (type.hasScope) return perCustomerJson(type);
  return {
    'type': type.api,
    'asOf': '2027-01-31',
    ...range,
    'rows': list,
    'totals': totals,
  };
}

/// Interest / penalty report: Amit has two loans (subtotal), Sandeep one.
Map<String, dynamic> perCustomerJson(ReportType type, {bool allLoans = false}) {
  Map<String, dynamic> row(
    String id,
    String name,
    String loan,
    double total,
    double paid,
    double waived,
  ) => {
    'borrowerId': id,
    'borrower': name,
    'mobile': '98$id',
    'loanNumber': loan,
    'kind': 'emi',
    'status': 'active',
    'givenOn': '2026-12-01',
    'total': total,
    'paid': paid,
    'waived': waived,
    'left': total - paid - waived,
  };
  return {
    'type': type.api,
    'asOf': '2027-01-31',
    'from': null,
    'to': null,
    'scope': allLoans ? 'all' : 'open',
    'rows': [
      row('1', 'Amit', 'Loan-1', 18000, 3000, 0),
      row('1', 'Amit', 'Loan-2', 9000, 0, 0),
      row('2', 'Sandeep', 'Loan-3', 18000, 18000, 0),
    ],
    'customers': [
      {
        'borrowerId': '1',
        'borrower': 'Amit',
        'mobile': '981',
        'loans': 2,
        'total': 27000,
        'paid': 3000,
        'waived': 0,
        'left': 24000,
      },
      {
        'borrowerId': '2',
        'borrower': 'Sandeep',
        'mobile': '982',
        'loans': 1,
        'total': 18000,
        'paid': 18000,
        'waived': 0,
        'left': 0,
      },
    ],
    'totals': {
      'customers': 2,
      'loans': 3,
      'total': 45000,
      'paid': 21000,
      'waived': 0,
      'left': 24000,
    },
  };
}

/// Suresh: ₹1,600.50 received, ₹300 waiting. Bina (login off): ₹700 rejected.
/// The lender: ₹2,000. Rows as the server: only when a person or all is asked.
Map<String, dynamic> employeeCollectionsJson({String? who}) {
  Map<String, dynamic> n(int count, num amount) => {
    'count': count,
    'amount': amount,
  };
  final people = [
    {
      'id': 'e1',
      'name': 'Suresh Kumar',
      'active': true,
      'received': n(2, 1600.5),
      'byMode': {'cash': 1100.5, 'upi': 500},
      'waiting': n(1, 300),
      'rejected': n(0, 0),
    },
    {
      'id': 'e2',
      'name': 'Bina',
      'active': false,
      'received': n(0, 0),
      'byMode': <String, dynamic>{},
      'waiting': n(0, 0),
      'rejected': n(1, 700),
    },
    {
      'id': null,
      'name': null,
      'active': true,
      'received': n(1, 2000),
      'byMode': {'bank': 2000},
      'waiting': n(0, 0),
      'rejected': n(0, 0),
    },
  ];
  Map<String, dynamic> row(
    String id,
    String status,
    num amount,
    String mode,
    String receiptNo, {
    String? by = 'e1',
    String? name = 'Suresh Kumar',
    String? reason,
  }) => {
    'id': id,
    'status': status,
    'date': '2027-01-05',
    'amount': amount,
    'mode': mode,
    'purpose': 'kisht',
    'receiptNo': receiptNo,
    'reason': reason,
    'employeeId': by,
    'employeeName': name,
    'borrower': 'Borrower $id',
    'mobile': '9876500001',
    'loanNumber': 'Loan-7',
  };
  final rows = [
    row('r1', 'received', 1100.5, 'cash', 'C-0001'),
    row('r2', 'received', 500, 'upi', 'C-0002'),
    row('r3', 'waiting', 300, 'cash', 'C-0003'),
    row(
      'r4',
      'rejected',
      700,
      'cash',
      'C-0004',
      by: 'e2',
      name: 'Bina',
      reason: 'Cash not received',
    ),
    row('r5', 'received', 2000, 'bank', 'R-0003', by: null, name: null),
  ];
  final id = who == 'self' ? null : who;
  final everybody = who == null || who == 'all';
  return {
    'asOf': '2027-01-20',
    'from': '2027-01-01',
    'to': '2027-01-31',
    'people': everybody ? people : [people.firstWhere((p) => p['id'] == id)],
    'totals': everybody
        ? {
            'received': n(3, 3600.5),
            'byMode': {'cash': 1100.5, 'upi': 500, 'bank': 2000},
            'waiting': n(1, 300),
            'rejected': n(1, 700),
          }
        : people.firstWhere((p) => p['id'] == id),
    'rows': who == null
        ? const <Map<String, dynamic>>[]
        : [
            for (final r in rows)
              if (everybody || r['employeeId'] == id) r,
          ],
  };
}

class FakeReportsRepository implements ReportsRepository {
  /// Months asked on the Graphs page.
  final monthlyCalls = <DateTime>[];
  Object? monthlyFailWith;

  /// What the fake server sends for a month (default: [monthlyJson]).
  Map<String, dynamic> Function(DateTime month)? monthlyFor;

  @override
  Future<MonthlyReport> monthly(DateTime month) async {
    monthlyCalls.add(month);
    if (monthlyFailWith != null) {
      final e = monthlyFailWith!;
      monthlyFailWith = null;
      throw e;
    }
    return MonthlyReport.fromJson((monthlyFor ?? monthlyJson)(month));
  }

  final calls = <(KamaiPeriod, int?)>[];
  Object? failWith;
  final statementCalls = <(ReportType, DateTime?, DateTime?)>[];

  /// The "all loans" choice sent with each statement call.
  final allLoansAsked = <bool>[];
  Object? statementFailWith;

  /// Rows the fake server sends for a statement (default: a few of each type).
  Map<String, dynamic> Function(ReportType type)? statementJson;

  @override
  Future<ReportStatement> statement(
    ReportType type, {
    DateTime? from,
    DateTime? to,
    bool allLoans = false,
    String? assignedTo,
    ExpectedShow show = ExpectedShow.all,
  }) async {
    statementCalls.add((type, from, to));
    showAsked.add(show);
    allLoansAsked.add(allLoans);
    assignedToAsked.add(assignedTo);
    if (statementFailWith != null) {
      final e = statementFailWith!;
      statementFailWith = null;
      throw e;
    }
    return ReportStatement.fromJson(
      (statementJson ?? sampleStatementJson)(type),
    );
  }

  final parCalls = <(String?, String)>[];
  Object? parFailWith;

  /// The from–to sent with each profit call (null = by year).
  final kamaiRanges = <(DateTime, DateTime)?>[];

  /// The Paid / Unpaid filter sent with each statement call.
  final showAsked = <ExpectedShow>[];

  /// The "Assigned to" filter sent with each statement / risk / profit call.
  final assignedToAsked = <String?>[];

  /// Dealer names the fake server knows.
  List<String> dealerNames = const [];

  @override
  Future<List<String>> dealers() async => dealerNames;

  /// Dates and person asked for in "Collection by employee".
  final employeeCalls = <(DateTime, DateTime, String?)>[];
  Object? employeesFailWith;

  @override
  Future<EmployeeCollections> employeeCollections({
    required DateTime from,
    required DateTime to,
    String? who,
  }) async {
    employeeCalls.add((from, to, who));
    if (employeesFailWith != null) {
      final e = employeesFailWith!;
      employeesFailWith = null;
      throw e;
    }
    return EmployeeCollections.fromJson(employeeCollectionsJson(who: who));
  }

  @override
  Future<ParReport> par({
    String? bucket,
    String search = '',
    String? assignedTo,
  }) async {
    parCalls.add((bucket, search));
    assignedToAsked.add(assignedTo);
    if (parFailWith != null) {
      final e = parFailWith!;
      parFailWith = null;
      throw e;
    }
    return ParReport.fromJson(parJson(bucket: bucket, search: search));
  }

  @override
  Future<KamaiReport> kamai({
    required KamaiPeriod period,
    int? year,
    DateTime? from,
    DateTime? to,
    String? assignedTo,
  }) async {
    calls.add((period, year));
    assignedToAsked.add(assignedTo);
    kamaiRanges.add(from == null ? null : (from, to!));
    if (failWith != null) {
      final e = failWith!;
      failWith = null;
      throw e;
    }
    return KamaiReport.fromJson(
      period == KamaiPeriod.year
          ? yearJson()
          : monthJson(year ?? 2027, empty: year == 2026),
    );
  }
}

Future<FakeReportsRepository> pumpReports(
  WidgetTester tester, [
  FakeReportsRepository? repo,
]) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final r = repo ?? FakeReportsRepository();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: BlocProvider(
          create: (_) => ReportsCubit(r)..load(),
          child: const ReportsPage(),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return r;
}

void main() {
  test('model: bars, total, current bar with expected', () {
    final k = KamaiReport.fromJson(monthJson(2027));
    expect(k.bars, hasLength(12));
    expect(k.total.total, 7500);
    expect(k.current!.label, 'Apr');
    expect(k.current!.expected, 4100);
    expect(k.bars.first.expected, isNull);
    expect([k.firstYear, k.lastYear, k.year], [2026, 2027, 2027]);
  });

  test('HTTP: GET /reports/kamai with period and year', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter(
      (o) => (
        200,
        {
          'success': true,
          'data': {
            'kamai': o.queryParameters['period'] == 'year'
                ? yearJson()
                : monthJson(2026),
          },
        },
      ),
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ReportsRepositoryImpl(
      DioClient(storage: SecureStorage(), dio: dio),
    );
    expect(
      (await repo.kamai(period: KamaiPeriod.month, year: 2026)).year,
      2026,
    );
    expect(adapter.requests.last.path, '/reports/kamai');
    expect(adapter.requests.last.queryParameters, {
      'period': 'month',
      'year': 2026,
    });
    expect(
      (await repo.kamai(period: KamaiPeriod.year, year: 2026)).period,
      KamaiPeriod.year,
    );
    expect(adapter.requests.last.queryParameters, {
      'period': 'year',
    }); // year only for months
  });

  group('Reports tab', () {
    testWidgets('total, split, this month with expected, chart legend', (
      tester,
    ) async {
      await pumpReports(tester);
      expect(find.text('Profit in 2027'), findsOneWidget);
      expect(
        find.textContaining('Kamai'),
        findsNothing,
      ); // owner: say Profit, not Kamai
      expect(find.textContaining('kamai'), findsNothing);
      expect(find.text('₹7,500'), findsOneWidget);
      expect(find.textContaining('This month so far ₹2,000'), findsOneWidget);
      expect(
        find.textContaining('~₹4,100 if every EMI due this month is paid'),
        findsOneWidget,
      );
      expect(find.text('Profit by month'), findsOneWidget);
      expect(find.text('Expected (this month)'), findsOneWidget);
      expect(find.text('Apr'), findsOneWidget);
    });

    testWidgets('tap a bar: breakup sheet', (tester) async {
      await pumpReports(tester);
      await tester.tap(find.byKey(const ValueKey('kamai-bar-2027-04')));
      await tester.pumpAndSettle();
      expect(find.text('Profit · April 2027'), findsOneWidget);
      expect(find.text('₹1,500'), findsWidgets);
      expect(find.text('₹500'), findsWidgets);
      expect(find.text('~₹4,100'), findsOneWidget);
    });

    testWidgets(
      'previous year: loads it; nothing there says so; cannot go before the first year',
      (tester) async {
        final repo = await pumpReports(tester);
        await tester.tap(find.byTooltip('Previous year'));
        await tester.pumpAndSettle();
        expect(repo.calls.last, (KamaiPeriod.month, 2026));
        expect(find.text('Profit in 2026'), findsOneWidget);
        expect(
          find.textContaining('No profit yet in this time.'),
          findsOneWidget,
        );
        final back = tester.widget<IconButton>(
          find.widgetWithIcon(IconButton, Icons.chevron_left_rounded),
        );
        expect(back.onPressed, isNull);
      },
    );

    testWidgets('Yearly: one bar per year', (tester) async {
      final repo = await pumpReports(tester);
      await tester.tap(find.text('Yearly'));
      await tester.pumpAndSettle();
      expect(repo.calls.last.$1, KamaiPeriod.year);
      expect(find.text('Profit, all years'), findsOneWidget);
      expect(find.text('Profit by year'), findsOneWidget);
      expect(find.byTooltip('Previous year'), findsNothing);
      expect(find.text('2026'), findsOneWidget);
    });

    testWidgets('error first time: message and Try again', (tester) async {
      final repo = FakeReportsRepository()
        ..failWith = ApiException('Server is down', statusCode: 500);
      await pumpReports(tester, repo);
      expect(find.text('Server is down'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Profit in 2027'), findsOneWidget);
    });
  });
}

/// Graphs page sample: Jan 2027 = 30,000 + 12,000 + 2,000 + 1,000; Dec 2026 empty.
/// Payments start in Nov 2026; "this month" is Jan 2027.
Map<String, dynamic> monthlyJson(DateTime month) {
  final ym = '${month.year}-${month.month.toString().padLeft(2, '0')}';
  const names = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  final full = ym == '2027-01';
  return {
    'month': ym,
    'label': '${names[month.month - 1]} ${month.year}',
    'current': ym == '2027-01',
    'firstMonth': '2026-11',
    'lastMonth': '2027-01',
    'collected': full
        ? {
            'principal': 30000,
            'interest': 12000,
            'penalty': 2000,
            'charges': 1000,
            'total': 45000,
          }
        : ym == '2026-11'
        ? {
            'principal': 9000,
            'interest': 1000,
            'penalty': 0,
            'charges': 0,
            'total': 10000,
          }
        : {
            'principal': 0,
            'interest': 0,
            'penalty': 0,
            'charges': 0,
            'total': 0,
          },
    'profit': full ? 15000 : (ym == '2026-11' ? 1000 : 0),
    'payments': full ? 18 : (ym == '2026-11' ? 3 : 0),
    'loans': full ? 9 : (ym == '2026-11' ? 1 : 0),
  };
}
