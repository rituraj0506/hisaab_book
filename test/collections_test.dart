// Step 7 (Flutter) — Collections: models, HTTP, the three lists, Collect from the list.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/routes/app_routes.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/collections/data/collections_repository_impl.dart';
import 'package:hisabbook/features/collections/data/models/collection_models.dart';
import 'package:hisabbook/features/collections/data/models/dues_models.dart';
import 'package:hisabbook/features/collections/presentation/cubits/dues_cubit.dart';
import 'package:hisabbook/features/collections/domain/collections_repository.dart';
import 'package:hisabbook/features/collections/presentation/pages/collections_page.dart';
import 'package:hisabbook/features/loans/domain/loans_repository.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';

import 'helpers/fake_adapter.dart';
import 'helpers/fake_payments_repository.dart';
import 'loan_create_test.dart' show FakeLoansRepository;
import 'loan_view_test.dart' show saved, savedJson;

Map<String, dynamic> itemJson({
  String id = 'l1',
  String name = 'Sandeep',
  String number = 'Loan-1',
  double overdue = 2200,
  int overdueCount = 2,
  int days = 2,
  double today = 1100,
  double upcoming = 7700,
  double charges = 0,
}) => {
  'loan': savedJson(
    id: id,
    name: name,
    number: number,
    overdueCount: overdueCount,
    overdueAmount: overdue,
    daysOverdue: days,
  ),
  'overdue': {'amount': overdue, 'count': overdueCount, 'days': days},
  'dueToday': {'amount': today, 'count': today > 0 ? 1 : 0},
  'upcoming': {
    'amount': upcoming,
    'count': upcoming > 0 ? 7 : 0,
    'nextDueOn': upcoming > 0 ? '2027-01-06' : null,
  },
  'charges': charges,
  'collectNow': charges + overdue + today,
};

Map<String, dynamic> dataJson(
  String view,
  List<Map<String, dynamic>> items, {
  int days = 7,
}) => {
  'asOf': '2027-01-05',
  'view': view,
  'days': days,
  'upcomingTill': '2027-01-12',
  'summary': {
    'today': {'count': 1, 'amount': 1100},
    'overdue': {'count': 2, 'amount': 4400},
    'upcoming': {'count': 1, 'amount': 7700},
    'collectedToday': {'count': 3, 'amount': 5000},
  },
  'items': items,
};

/// Fake server for /collections and /collections/dues: answers from [byView] /
/// [dues] and records each call. Without [dues], the by-date lists are made from
/// [byView] (today → To collect, overdue → Overdue).
class FakeCollectionsRepository implements CollectionsRepository {
  FakeCollectionsRepository(this.byView, {this.dues});

  final Map<CollectionView, List<Map<String, dynamic>>> byView;
  final Map<DuesMode, List<Map<String, dynamic>>>? dues;
  final duesCalls = <({DuesMode mode, DateTime? from, DateTime? to, String search})>[];
  final duesCursors = <String?>[];

  @override
  Future<DuesData> loadDues({
    required DuesMode mode,
    DateTime? from,
    DateTime? to,
    String search = '',
    String? cursor,
    int limit = 30,
  }) async {
    duesCalls.add((mode: mode, from: from, to: to, search: search));
    duesCursors.add(cursor);
    if (failWith != null) {
      final e = failWith!;
      failWith = null;
      throw e;
    }
    final all = dues?[mode] ??
        [
          for (final i in byView[mode == DuesMode.overdue ? CollectionView.overdue : CollectionView.today] ?? const <Map<String, dynamic>>[])
            dueFromItem(i, mode),
        ];
    final items = all
        .where((i) => search.isEmpty || ((i['loan'] as Map)['borrower']['name'] as String).toLowerCase().contains(search.toLowerCase()))
        .toList();
    final start = cursor == null ? 0 : int.parse(cursor);
    final page = items.skip(start).take(pageSize).toList();
    final next = start + pageSize < items.length ? '${start + pageSize}' : null;
    final whole = duesJson(mode.api, items);
    return DuesData.fromJson({...whole, 'items': page, 'nextCursor': next});
  }
  final calls = <({CollectionView view, int days, String search})>[];

  /// The cursor sent with each call (null = first page).
  final cursors = <String?>[];

  /// Loans per page the fake server sends (the app asks for 30).
  int pageSize = 30;
  Object? failWith;
  Object? failMoreWith;

  @override
  Future<CollectionsData> load({
    required CollectionView view,
    int days = 7,
    String search = '',
    String? cursor,
    int limit = 30,
  }) async {
    calls.add((view: view, days: days, search: search));
    cursors.add(cursor);
    if (cursor != null && failMoreWith != null) {
      final e = failMoreWith!;
      failMoreWith = null;
      throw e;
    }
    if (failWith != null) {
      final e = failWith!;
      failWith = null;
      throw e;
    }
    final items = (byView[view] ?? const [])
        .where(
          (i) =>
              search.isEmpty ||
              ((i['loan'] as Map)['borrower']['name'] as String)
                  .toLowerCase()
                  .contains(search.toLowerCase()),
        )
        .toList();
    // Cursor = how many came before (a real server sends an opaque key).
    final start = cursor == null ? 0 : int.parse(cursor);
    final page = items.skip(start).take(pageSize).toList();
    final next = start + pageSize < items.length ? '${start + pageSize}' : null;
    return CollectionsData.fromJson({
      ...dataJson(view.api, page, days: days),
      'total': items.length,
      'nextCursor': next,
    });
  }
}


/// One loan on the by-date list (GET /collections/dues).
Map<String, dynamic> dueJson({
  String id = 'l1',
  String name = 'Sandeep',
  String number = 'Loan-1',
  String? vehicle,
  bool late = true,
  double amount = 2200,
  double penaltyLeft = 0,
  String? purpose,
  String? purposeOther,
}) => {
  'loan': {
    ...savedJson(id: id, name: name, number: number),
    'asset': vehicle == null ? null : {'vehicleNumber': vehicle},
    'purpose': purpose ?? (vehicle == null ? null : 'e_rickshaw'),
    'purposeOther': purposeOther,
    'penaltyLeft': penaltyLeft,
  },
  'kishte': late
      ? [
          {'no': 1, 'dueOn': '2027-01-03', 'left': amount / 2, 'late': true},
          {'no': 2, 'dueOn': '2027-01-04', 'left': amount / 2, 'late': true},
        ]
      : [
          {'no': 3, 'dueOn': '2027-01-05', 'left': amount, 'late': false},
        ],
  'firstDueOn': late ? '2027-01-03' : '2027-01-05',
  'lastDueOn': late ? '2027-01-04' : '2027-01-05',
  'daysLate': late ? 2 : 0,
  'amount': amount,
};

Map<String, dynamic> duesJson(String mode, List<Map<String, dynamic>> items, {String? next, int? loans}) => {
  'asOf': '2027-01-05',
  'mode': mode,
  'from': null,
  'to': '2027-01-04',
  'total': {
    'loans': loans ?? items.length,
    'kishte': items.fold<int>(0, (t, i) => t + (i['kishte'] as List).length),
    'amount': items.fold<double>(0, (t, i) => t + (i['amount'] as num).toDouble()),
  },
  'items': items,
  'nextCursor': next,
};

/// An old-style collections item turned into a by-date item (so older tests keep working):
/// overdue → its late amount, otherwise what is due today (or late).
Map<String, dynamic> dueFromItem(Map<String, dynamic> item, DuesMode mode) {
  final overdue = ((item['overdue'] as Map)['amount'] as num).toDouble();
  final today = ((item['dueToday'] as Map)['amount'] as num).toDouble();
  final amount = mode == DuesMode.overdue || today == 0 ? overdue : today;
  final late = mode == DuesMode.overdue || today == 0;
  return {
    ...dueJson(late: late, amount: amount),
    'loan': {...item['loan'] as Map<String, dynamic>, 'penaltyLeft': item['penalty'] ?? 0},
  };
}

Future<FakePaymentsRepository> pumpCollections(
  WidgetTester tester,
  FakeCollectionsRepository repo, {
  CollectionView view = CollectionView.today,
}) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final payments = FakePaymentsRepository(
    loanAfter: (_) => saved(savedJson()..['totalOutstanding'] = 114700),
  );
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<CollectionsRepository>.value(value: repo),
        RepositoryProvider<LoansRepository>.value(
          value: FakeLoansRepository()..saved.add(saved(savedJson())),
        ),
        RepositoryProvider<PaymentsRepository>.value(value: payments),
      ],
      child: MaterialApp(
        theme: AppTheme.light,
        onGenerateRoute: AppRoutes.onGenerateRoute,
        home: Builder(
          builder: (context) => Scaffold(
            body: Center(
              child: TextButton(
                onPressed: () => CollectionsPage.open(context, view),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      ),
    ),
  );
  await tester.tap(find.text('open'));
  await tester.pumpAndSettle();
  return payments;
}

void main() {
  test('models: paging fields and joining two pages', () {
    final first = CollectionsData.fromJson({
      ...dataJson('today', [itemJson()]),
      'total': 2,
      'nextCursor': 'c1',
    });
    expect([first.total, first.nextCursor], [2, 'c1']);
    final second = CollectionsData.fromJson({
      ...dataJson('today', [itemJson(id: 'l2', name: 'Amit')]),
      'total': 2,
      'nextCursor': null,
    });
    final both = first.followedBy(second);
    expect(both.items.map((i) => i.loan.borrowerName), ['Sandeep', 'Amit']);
    expect([both.total, both.nextCursor], [2, null]);
    // An old server without paging fields: everything on one page.
    final old = CollectionsData.fromJson(dataJson('today', [itemJson()]));
    expect([old.total, old.nextCursor], [1, null]);
  });

  test('models: summary, item amounts, the loan inside', () {
    final d = CollectionsData.fromJson(
      dataJson('overdue', [itemJson(charges: 200)]),
    );
    expect(d.view, CollectionView.overdue);
    expect(d.summary.overdue, const CollectionTotal(count: 2, amount: 4400));
    expect(d.summary.collectedToday.amount, 5000);
    expect(d.summary.of(CollectionView.upcoming).amount, 7700);
    final i = d.items.single;
    expect(
      [
        i.overdueAmount,
        i.overdueCount,
        i.overdueDays,
        i.dueTodayAmount,
        i.charges,
        i.collectNow,
      ],
      [2200, 2, 2, 1100, 200, 3500],
    );
    expect(i.upcomingFrom, DateTime(2027, 1, 6));
    expect(i.loan.borrowerName, 'Sandeep');
  });

  test('HTTP: GET /collections with view, days and search', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter(
      (_) => (200, {'success': true, 'data': dataJson('upcoming', [])}),
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = CollectionsRepositoryImpl(
      DioClient(storage: SecureStorage(), dio: dio),
    );
    final data = await repo.load(
      view: CollectionView.upcoming,
      days: 15,
      search: ' amit ',
    );
    expect(data.view, CollectionView.upcoming);
    expect(adapter.requests.last.path, '/collections');
    expect(adapter.requests.last.queryParameters, {
      'view': 'upcoming',
      'days': 15,
      'search': 'amit',
      'limit': 30,
    });
    await repo.load(view: CollectionView.today);
    expect(adapter.requests.last.queryParameters, {
      'view': 'today',
      'days': 7,
      'limit': 30,
    });
    await repo.load(view: CollectionView.today, cursor: 'abc', limit: 10);
    expect(adapter.requests.last.queryParameters, {
      'view': 'today',
      'days': 7,
      'limit': 10,
      'cursor': 'abc',
    });
  });


  // -------------------------------------------------------------------------
  // Collections by date (client requirement #2, 11 Dec 2026).
  group('by date: models and HTTP', () {
    test('preset dates on a day', () {
      final t = DateTime(2027, 1, 20, 15);
      expect(DuesDates.of(DuesPreset.today, t), DuesDates(DuesPreset.today, DateTime(2027, 1, 20), DateTime(2027, 1, 20)));
      expect(DuesDates.of(DuesPreset.allLate, t).from, isNull);
      expect(DuesDates.of(DuesPreset.allLate, t).to, DateTime(2027, 1, 19));
      final m = DuesDates(DuesPreset.range, DateTime(2028, 2, 1), DateTime(2028, 2, 29));
      expect(DuesDates.of(DuesPreset.today, t).text, '20/01/2027');
      expect(m.text, '01/02/2028 – 29/02/2028');
      expect(DuesDates.of(DuesPreset.allLate, t).text, 'Till 19/01/2027');
    });

    test('dues answer: total for all pages, items, joining pages', () {
      final first = DuesData.fromJson(duesJson('overdue', [dueJson()], next: 'c1', loans: 2));
      expect([first.mode, first.loans, first.total, first.nextCursor], [DuesMode.overdue, 2, 2200.0, 'c1']);
      final i = first.items.single;
      expect([i.daysLate, i.amount, i.kishte.length, i.kishte.first.late], [2, 2200.0, 2, true]);
      final both = first.followedBy(DuesData.fromJson(duesJson('overdue', [dueJson(id: 'l2', name: 'Amit')])));
      expect(both.items.map((x) => x.loan.borrowerName), ['Sandeep', 'Amit']);
      expect([both.loans, both.nextCursor], [2, null]);
    });

    test('HTTP: GET /collections/dues with mode, dates, search, paging', () async {
      FlutterSecureStorage.setMockInitialValues({});
      final adapter = FakeAdapter((_) => (200, {'success': true, 'data': duesJson('collect', [])}));
      final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = adapter;
      final repo = CollectionsRepositoryImpl(DioClient(storage: SecureStorage(), dio: dio));
      await repo.loadDues(mode: DuesMode.collect, from: DateTime(2026, 12, 2), to: DateTime(2026, 12, 2), search: ' up32 ');
      expect(adapter.requests.last.path, '/collections/dues');
      expect(adapter.requests.last.queryParameters, {
        'mode': 'collect', 'from': '2026-12-02', 'to': '2026-12-02', 'search': 'up32', 'limit': 30,
      });
      await repo.loadDues(mode: DuesMode.overdue, to: DateTime(2026, 12, 1), cursor: 'c9');
      expect(adapter.requests.last.queryParameters, {'mode': 'overdue', 'to': '2026-12-01', 'limit': 30, 'cursor': 'c9'});
    });

    test('cubit: Today on Collect, All late on Overdue; ✕ goes back; a range is capped at a year', () async {
      final repo = FakeCollectionsRepository({});
      final c = DuesCubit(repo, today: DateTime(2027, 1, 20));
      expect(c.state.dates.preset, DuesPreset.today);
      expect(c.isDefault, isTrue);
      c.selectRange(DateTime(2025, 1, 1), DateTime(2027, 1, 1));
      expect(c.state.dates.to, DateTime(2026, 1, 2)); // 366 days
      expect(c.isDefault, isFalse);
      c.selectDate(DateTime(2026, 12, 2, 18));
      expect(c.state.dates, DuesDates(DuesPreset.date, DateTime(2026, 12, 2), DateTime(2026, 12, 2)));
      await Future<void>.delayed(Duration.zero);
      expect(repo.duesCalls.last.from, DateTime(2026, 12, 2));
      c.resetDates();
      expect(c.state.dates, DuesDates.of(DuesPreset.today, DateTime(2027, 1, 20)));
      await Future<void>.delayed(Duration.zero);
      expect(repo.duesCalls.last.from, DateTime(2027, 1, 20));
      await c.close();

      final o = DuesCubit(repo, mode: DuesMode.overdue, today: DateTime(2027, 1, 20));
      expect(o.state.dates.preset, DuesPreset.allLate);
      o.selectDate(DateTime(2027, 1, 5));
      o.resetDates();
      expect(o.state.dates.preset, DuesPreset.allLate);
      expect(o.state.dates.from, isNull);
      await o.close();
    });
  });

  group('by date: screen', () {
    testWidgets('Collect Payment: today, total card, cards like the client screen', (tester) async {
      final repo = FakeCollectionsRepository({}, dues: {
        DuesMode.collect: [
          dueJson(vehicle: 'UP 32 AB 1234', late: false, amount: 1100),
          dueJson(id: 'l2', name: 'Amit', number: 'Loan-2', late: false, amount: 1100),
        ],
      });
      await pumpCollections(tester, repo);
      expect(find.text('Collect payment'), findsOneWidget); // title
      final now = DateTime.now();
      final todayText = '${now.day.toString().padLeft(2, '0')}/${now.month.toString().padLeft(2, '0')}/${now.year}';
      expect(tester.widget<Text>(find.byKey(const Key('dues-dates'))).data, 'Today · $todayText');
      expect(tester.widget<Text>(find.byKey(const Key('dues-total'))).data, '₹2,200');
      expect(find.text('2 loans · 2 EMIs'), findsOneWidget);
      // Vehicle number on top only where the loan has one; never "Reg. No.".
      expect(find.text('Vehicle no. : UP 32 AB 1234'), findsOneWidget);
      expect(find.textContaining('Reg. No'), findsNothing);
      for (final label in ['Customer name', 'Type', 'Agreement no.', 'Amount']) {
        expect(find.text(label), findsNWidgets(2), reason: label);
      }
      expect(find.text('Loan-2'), findsOneWidget);
      // What the loan was for: only where it was chosen (Loan-2 is an older loan).
      expect(find.text('Loan for'), findsOneWidget);
      expect(find.text('E-rickshaw'), findsOneWidget);
      expect(find.text('Collect ₹1,100'), findsNWidgets(2));
      expect(repo.duesCalls.single.mode, DuesMode.collect);
      // Simple (owner, 11 Dec 2026): no mode tabs, no preset chips; one date box + Range.
      for (final gone in ['To collect', 'Overdue', 'Next 7 days', 'This month', 'All late', 'Pick date', 'Pick range', 'Late']) {
        expect(find.text(gone), findsNothing, reason: gone);
      }
      expect(find.byType(SegmentedButton<DuesMode>), findsNothing);
      expect(find.byType(ChoiceChip), findsNothing);
      expect(find.byKey(const Key('dues-date-box')), findsOneWidget);
      expect(find.text('Range'), findsOneWidget);
      expect(find.byKey(const Key('dues-dates-clear')), findsNothing); // already today
    });

    testWidgets('Overdue tile: all late EMIs, days late in red; no To collect tab', (tester) async {
      final repo = FakeCollectionsRepository({}, dues: {DuesMode.overdue: [dueJson()]});
      await pumpCollections(tester, repo, view: CollectionView.overdue);
      expect(find.text('Overdue'), findsWidgets);
      expect(repo.duesCalls.single.mode, DuesMode.overdue);
      expect(repo.duesCalls.single.from, isNull); // every late EMI
      expect(tester.widget<Text>(find.byKey(const Key('dues-dates'))).data, 'All late EMIs');
      expect(find.text('Late amount'), findsOneWidget);
      expect(find.text('2 EMIs · 03/01 – 04/01 · 2 days late'), findsOneWidget);
      expect(find.text('To collect'), findsNothing);
      expect(find.byKey(const Key('dues-dates-clear')), findsNothing);
    });

    testWidgets('an old "upcoming" link just opens Collect payment on Today', (tester) async {
      // "Due This Week" was removed from Home (owner, 11 Dec 2026); nothing breaks if asked.
      final repo = FakeCollectionsRepository({});
      await pumpCollections(tester, repo, view: CollectionView.upcoming);
      final now = DateTime.now();
      final t = DateTime(now.year, now.month, now.day);
      expect(repo.duesCalls.single.mode, DuesMode.collect);
      expect(repo.duesCalls.single.from, t);
      expect(repo.duesCalls.single.to, t);
      expect(find.textContaining('Nothing to collect on'), findsOneWidget);
      expect(find.byKey(const Key('dues-dates-clear')), findsNothing);
    });

    testWidgets('date box: one date from the calendar; Range: from–to; ✕ back to Today', (tester) async {
      final repo = FakeCollectionsRepository({});
      await pumpCollections(tester, repo);
      final now = DateTime.now();
      final t = DateTime(now.year, now.month, now.day);
      String d(DateTime x) => '${x.day.toString().padLeft(2, '0')}/${x.month.toString().padLeft(2, '0')}/${x.year}';

      // One date: tap the box, choose the 1st of the month.
      await tester.tap(find.byKey(const Key('dues-date-box')));
      await tester.pumpAndSettle();
      expect(find.byType(DatePickerDialog), findsOneWidget);
      final first = DateTime(t.year, t.month, t.day == 1 ? 2 : 1);
      await tester.tap(find.text('${first.day}').last);
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(repo.duesCalls.last.from, first);
      expect(repo.duesCalls.last.to, first);
      expect(tester.widget<Text>(find.byKey(const Key('dues-dates'))).data, d(first));

      // ✕ back to today.
      await tester.tap(find.byKey(const Key('dues-dates-clear')));
      await tester.pumpAndSettle();
      expect(repo.duesCalls.last.from, t);
      expect(tester.widget<Text>(find.byKey(const Key('dues-dates'))).data, 'Today · ${d(t)}');

      // Range opens the range picker.
      await tester.tap(find.text('Range'));
      await tester.pumpAndSettle();
      expect(find.byType(DateRangePickerDialog), findsOneWidget);
    });

    testWidgets('cards say what the loan was for: Business, the lender\'s own text for Other', (tester) async {
      final repo = FakeCollectionsRepository({}, dues: {
        DuesMode.overdue: [
          dueJson(purpose: 'business'),
          dueJson(id: 'l2', name: 'Amit', number: 'Loan-2', purpose: 'other', purposeOther: 'Shop goods'),
          dueJson(id: 'l3', name: 'Ravi', number: 'Loan-3'),
        ],
      });
      await pumpCollections(tester, repo, view: CollectionView.overdue);
      expect(find.text('Loan for'), findsNWidgets(2));
      expect(find.text('Business'), findsOneWidget);
      expect(find.text('Shop goods'), findsOneWidget);
      expect(find.text('Ravi'), findsOneWidget); // no purpose: card still fine, no "Loan for"
    });

    testWidgets('search waits for typing to stop; a vehicle number is sent as typed', (tester) async {
      final repo = FakeCollectionsRepository({}, dues: {DuesMode.collect: [dueJson(late: false)]});
      await pumpCollections(tester, repo);
      await tester.enterText(find.widgetWithText(TextField, 'Name, mobile, loan or vehicle no.'), 'up32');
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();
      expect(repo.duesCalls.last.search, 'up32');
    });

    testWidgets('error: message and Try again loads again', (tester) async {
      final repo = FakeCollectionsRepository({}, dues: {DuesMode.collect: [dueJson(late: false)]})
        ..failWith = ApiException('Server is down');
      await pumpCollections(tester, repo);
      expect(find.text('Server is down'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Sandeep'), findsOneWidget);
    });

    testWidgets('paging: every loan once, the total stays the whole list', (tester) async {
      final repo = FakeCollectionsRepository({}, dues: {
        DuesMode.collect: [for (var i = 0; i < 5; i++) dueJson(id: 'l$i', name: 'Borrower $i', late: false)],
      })..pageSize = 2;
      await pumpCollections(tester, repo);
      for (var i = 0; i < 5; i++) {
        await tester.scrollUntilVisible(find.text('Borrower $i'), 300, scrollable: find.byType(Scrollable).last);
      }
      await tester.pumpAndSettle();
      expect(find.text('All 5 loans shown'), findsOneWidget);
      expect(repo.duesCursors.where((c) => c != null), hasLength(2));
    });

    testWidgets('Collect from a card: sheet opens with that amount; the list reloads after', (tester) async {
      final repo = FakeCollectionsRepository({}, dues: {DuesMode.collect: [dueJson(late: false, amount: 1100)]});
      await pumpCollections(tester, repo);
      final before = repo.duesCalls.length;
      await tester.tap(find.text('Collect ₹1,100'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextField, '1100'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Collect ₹1,100').last);
      await tester.pumpAndSettle();
      expect(repo.duesCalls.length, greaterThan(before));
      expect(find.text('Receipt'), findsOneWidget); // snackbar action
    });

    testWidgets('tap a card: opens the loan, reloads on the way back', (tester) async {
      final repo = FakeCollectionsRepository({}, dues: {DuesMode.collect: [dueJson(late: false)]});
      await pumpCollections(tester, repo);
      final before = repo.duesCalls.length;
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(repo.duesCalls.length, greaterThan(before));
    });
  });
}
