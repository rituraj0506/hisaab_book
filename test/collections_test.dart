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

/// Fake server for /collections: answers from [byView] and records each call.
class FakeCollectionsRepository implements CollectionsRepository {
  FakeCollectionsRepository(this.byView);

  final Map<CollectionView, List<Map<String, dynamic>>> byView;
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

  group('widgets', () {
    testWidgets('today: totals, collected today, a card with late + today', (
      tester,
    ) async {
      await pumpCollections(
        tester,
        FakeCollectionsRepository({
          CollectionView.today: [itemJson()],
        }),
      );
      expect(find.text('Collections'), findsOneWidget);
      expect(find.text('Collected today ₹5,000 · 3 payments'), findsOneWidget);
      expect(find.text('₹1,100'), findsWidgets); // Today tile + card
      expect(find.text('₹4,400'), findsOneWidget); // Late tile
      expect(find.text('Sandeep'), findsOneWidget);
      expect(find.text('Kisht due today'), findsOneWidget);
      expect(find.text('₹2,200 late (2 days)'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Collect ₹3,300'),
        findsOneWidget,
      );
    });

    testWidgets(
      'Collect opens the sheet with late + today typed in; list reloads after',
      (tester) async {
        final repo = FakeCollectionsRepository({
          CollectionView.today: [itemJson()],
        });
        final payments = await pumpCollections(tester, repo);
        await tester.tap(find.widgetWithText(FilledButton, 'Collect ₹3,300'));
        await tester.pumpAndSettle(const Duration(milliseconds: 500));
        expect(find.text('Collect payment'), findsOneWidget);
        expect(
          tester
              .widget<TextField>(
                find.widgetWithText(TextField, 'Amount received'),
              )
              .controller!
              .text,
          '3300',
        );

        repo.byView[CollectionView.today] = []; // paid up
        await tester.tap(
          find.widgetWithText(FilledButton, 'Collect ₹3,300').last,
        );
        await tester.pumpAndSettle();
        expect(payments.collects.single.amount, 3300);
        expect(
          find.text('₹3,300 from Sandeep · ₹1,14,700 left'),
          findsOneWidget,
        );
        expect(repo.calls, hasLength(2));
        expect(find.text('Nothing due today'), findsOneWidget);
        await tester.pump(const Duration(seconds: 5));
      },
    );

    testWidgets('Late tab: loads overdue, shows kishte and days late', (
      tester,
    ) async {
      final repo = FakeCollectionsRepository({
        CollectionView.overdue: [
          itemJson(
            id: 'l2',
            name: 'Amit',
            number: 'Loan-2',
            overdue: 19666.66,
            days: 40,
            today: 0,
          ),
          itemJson(),
        ],
      });
      await pumpCollections(tester, repo);
      await tester.tap(find.text('Late'));
      await tester.pumpAndSettle();
      expect(repo.calls.last.view, CollectionView.overdue);
      expect(find.text('2 kishte · 40 days late'), findsOneWidget);
      expect(find.text('₹1,100 also due today'), findsOneWidget); // Sandeep
      expect(
        find.widgetWithText(FilledButton, 'Collect ₹19,666.66'),
        findsOneWidget,
      );
    });

    testWidgets('opened on Late from the Home tile', (tester) async {
      final repo = FakeCollectionsRepository({});
      await pumpCollections(tester, repo, view: CollectionView.overdue);
      expect(repo.calls.single.view, CollectionView.overdue);
      expect(find.text('No one is late'), findsOneWidget);
    });

    testWidgets('Coming up: day chips change the window', (tester) async {
      final repo = FakeCollectionsRepository({
        CollectionView.upcoming: [
          itemJson(overdue: 0, overdueCount: 0, days: 0, today: 0),
        ],
      });
      await pumpCollections(tester, repo, view: CollectionView.upcoming);
      expect(find.text('7 kishte · from 6 Jan'), findsOneWidget);
      expect(
        find.widgetWithText(FilledButton, 'Collect'),
        findsOneWidget,
      ); // nothing pending now
      await tester.tap(find.text('15 days'));
      await tester.pumpAndSettle();
      expect(repo.calls.last, (
        view: CollectionView.upcoming,
        days: 15,
        search: '',
      ));
      expect(find.text('Next 15 days'), findsOneWidget);
    });

    testWidgets('search waits for typing to stop; no match says so', (
      tester,
    ) async {
      final repo = FakeCollectionsRepository({
        CollectionView.today: [itemJson()],
      });
      await pumpCollections(tester, repo);
      await tester.enterText(find.byType(TextField), 'zzz');
      await tester.pump(const Duration(milliseconds: 100));
      expect(repo.calls, hasLength(1));
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(repo.calls.last.search, 'zzz');
      expect(find.text('No one matches "zzz"'), findsOneWidget);
    });

    testWidgets('error shows a retry that loads again', (tester) async {
      final repo = FakeCollectionsRepository({
        CollectionView.today: [itemJson()],
      })..failWith = ApiException('Server is down', statusCode: 500);
      await pumpCollections(tester, repo);
      expect(find.text('Server is down'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('Sandeep'), findsOneWidget);
    });

    List<Map<String, dynamic>> many(int n) => [
      for (var i = 0; i < n; i++)
        itemJson(
          id: 'p$i',
          name: 'Person ${i.toString().padLeft(2, '0')}',
          number: 'Loan-$i',
        ),
    ];

    testWidgets(
      'paging: 10 at a time, the next page comes on scroll, all 25 in the end',
      (tester) async {
        final repo = FakeCollectionsRepository({CollectionView.today: many(25)})
          ..pageSize = 10;
        await pumpCollections(tester, repo);
        expect(find.text('Person 00'), findsOneWidget);
        expect(repo.cursors, [null]);
        final list = find.byType(Scrollable).last;
        await tester.scrollUntilVisible(
          find.text('All 25 loans shown'),
          400,
          scrollable: list,
        );
        expect(repo.cursors, [null, '10', '20']);
        expect(find.text('Person 24'), findsOneWidget);
      },
    );

    testWidgets(
      'paging: a short first page still fetches the rest without a scroll',
      (tester) async {
        final repo = FakeCollectionsRepository({CollectionView.today: many(3)})
          ..pageSize = 2;
        await pumpCollections(tester, repo);
        expect(repo.cursors, [null, '2']);
        expect(find.text('Person 02'), findsOneWidget);
        expect(find.text('All 3 loans shown'), findsOneWidget);
      },
    );

    testWidgets(
      'paging: a failed next page keeps the list, no automatic retries; Try again loads it',
      (tester) async {
        final repo = FakeCollectionsRepository({CollectionView.today: many(3)})
          ..pageSize = 2
          ..failMoreWith = ApiException('Network', statusCode: 500);
        await pumpCollections(tester, repo);
        expect(find.text('Person 00'), findsOneWidget);
        expect(find.text('Person 02'), findsNothing);
        expect(find.text('Could not load more · Try again'), findsOneWidget);
        await tester.drag(find.byType(Scrollable).last, const Offset(0, -200));
        await tester.pumpAndSettle();
        expect(
          repo.cursors.where((c) => c == '2'),
          hasLength(1),
        ); // not hammered
        await tester.tap(find.text('Could not load more · Try again'));
        await tester.pumpAndSettle();
        expect(find.text('Person 02'), findsOneWidget);
        expect(find.text('All 3 loans shown'), findsOneWidget);
        expect(repo.cursors.where((c) => c == '2'), hasLength(2));
      },
    );

    testWidgets('paging: changing the tab starts again from page 1', (
      tester,
    ) async {
      final repo = FakeCollectionsRepository({
        CollectionView.today: many(3),
        CollectionView.overdue: many(3),
      })..pageSize = 2;
      await pumpCollections(tester, repo);
      await tester.tap(find.text('Late'));
      await tester.pumpAndSettle();
      expect(repo.calls[2].view, CollectionView.overdue);
      expect(repo.cursors[2], isNull);
      expect(find.text('All 3 loans shown'), findsOneWidget);
    });

    testWidgets('tap a card: opens the loan, reloads on the way back', (
      tester,
    ) async {
      final repo = FakeCollectionsRepository({
        CollectionView.today: [itemJson()],
      });
      await pumpCollections(tester, repo);
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      expect(find.text('Still to collect'), findsOneWidget); // loan details
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(repo.calls, hasLength(2));
    });
  });
}
