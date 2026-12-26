// Step 8 (Flutter) — Home on real data: model, HTTP, banner, collections strip,
// this month, recent loans (open without crashing), refresh after Collections.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/routes/app_routes.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/approvals/data/approvals_repository_impl.dart';
import 'package:hisabbook/features/approvals/domain/approvals_repository.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/presentation/cubits/auth_cubit.dart';
import 'package:hisabbook/features/borrowers/data/borrowers_repository_impl.dart';
import 'package:hisabbook/features/borrowers/domain/borrowers_repository.dart';
import 'package:hisabbook/features/collections/data/collections_repository_impl.dart';
import 'package:hisabbook/features/collections/domain/collections_repository.dart';
import 'package:hisabbook/features/dashboard/data/dashboard_repository_impl.dart';
import 'package:hisabbook/features/dashboard/data/models/dashboard_summary_model.dart';
import 'package:hisabbook/features/dashboard/domain/dashboard_repository.dart';
import 'package:hisabbook/features/dashboard/presentation/pages/dashboard_page.dart';
import 'package:hisabbook/features/loans/data/loans_repository_impl.dart';
import 'package:hisabbook/features/loans/domain/loans_repository.dart';
import 'package:hisabbook/features/payments/data/payments_repository_impl.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';

import 'collections_test.dart' show dataJson;
import 'helpers/fake_adapter.dart';
import 'kamai_test.dart' show monthlyJson;
import 'loan_view_test.dart' show savedJson;

Map<String, dynamic> dashboardJson({List<Map<String, dynamic>>? recent}) => {
  'asOf': '2027-01-05',
  'loanBook': {'total': 11000, 'principal': 10000, 'interest': 1000},
  'activeLoans': 1,
  'borrowers': {'total': 2, 'withOpenLoans': 1},
  'dueToday': {'count': 1, 'amount': 1100},
  'overdue': {'count': 2, 'amount': 4400},
  'upcoming': {'count': 3, 'amount': 7700, 'days': 7},
  'collectedToday': {'count': 1, 'amount': 3300},
  'collectedThisMonth': {'count': 4, 'amount': 15300},
  'givenThisMonth': {'count': 2, 'amount': 19500},
  'collectionsWaiting': {'count': 7, 'amount': 9900},
  'recentLoans':
      recent ??
      [savedJson(overdueCount: 2, overdueAmount: 2200, daysOverdue: 2)],
};

/// Fake backend for the Home screen; set [dashboardStatus] to fail it.
class HomeServer {
  int dashboardStatus = 200;
  List<Map<String, dynamic>>? recent;

  (int, Map<String, dynamic>) call(RequestOptions o) {
    if (o.path == '/dashboard') {
      if (dashboardStatus != 200) {
        return (
          dashboardStatus,
          {'success': false, 'message': 'Server is down'},
        );
      }
      return (
        200,
        {
          'success': true,
          'data': {'dashboard': dashboardJson(recent: recent)},
        },
      );
    }
    if (o.path == '/collections') {
      return (
        200,
        {
          'success': true,
          'data': dataJson(o.queryParameters['view'] as String, []),
        },
      );
    }
    if (o.path == '/loans/counts') {
      return (
        200,
        {
          'success': true,
          'data': {
            'counts': {'active': 1, 'closed': 0, 'cancelled': 0},
          },
        },
      );
    }
    if (o.path.startsWith('/loans/l1/transactions')) {
      return (
        200,
        {
          'success': true,
          'data': {'items': <dynamic>[]},
        },
      );
    }
    if (o.path == '/reports/monthly') {
      final m = o.queryParameters['month'] as String;
      return (
        200,
        {
          'success': true,
          'data': {
            'monthly': monthlyJson(
              DateTime(int.parse(m.substring(0, 4)), int.parse(m.substring(5))),
            ),
          },
        },
      );
    }
    if (o.path == '/loans/l1') {
      return (
        200,
        {
          'success': true,
          'data': {'loan': savedJson()},
        },
      );
    }
    return (
      200,
      {
        'success': true,
        'data': {
          'items': <dynamic>[],
          'nextCursor': null,
          'waiting': <dynamic>[],
        },
      },
    );
  }
}

Future<FakeAdapter> pumpHome(WidgetTester tester, HomeServer server) async {
  FlutterSecureStorage.setMockInitialValues({});
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final storage = SecureStorage();
  final adapter = FakeAdapter(server.call);
  final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
    ..httpClientAdapter = adapter;
  final client = DioClient(storage: storage, dio: dio);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<DashboardRepository>(
          create: (_) => DashboardRepositoryImpl(client),
        ),
        RepositoryProvider<BorrowersRepository>(
          create: (_) => BorrowersRepositoryImpl(client),
        ),
        RepositoryProvider<LoansRepository>(
          create: (_) => LoansRepositoryImpl(client),
        ),
        RepositoryProvider<PaymentsRepository>(
          create: (_) => PaymentsRepositoryImpl(client),
        ),
        RepositoryProvider<CollectionsRepository>(
          create: (_) => CollectionsRepositoryImpl(client),
        ),
        RepositoryProvider<ReportsRepository>(
          create: (_) => ReportsRepositoryImpl(client),
        ),
        RepositoryProvider<ApprovalsRepository>(
          create: (_) => ApprovalsRepositoryImpl(client),
        ),
      ],
      child: BlocProvider(
        create: (_) =>
            AuthCubit(AuthRepositoryImpl(client: client, storage: storage)),
        child: MaterialApp(
          theme: AppTheme.light,
          initialRoute: AppRoutes.home,
          onGenerateRoute: AppRoutes.onGenerateRoute,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return adapter;
}

final homeList = find
    .descendant(
      of: find.byType(DashboardPage),
      matching: find.byType(Scrollable),
    )
    .first;

int dashboardCalls(FakeAdapter a) =>
    a.paths.where((p) => p == '/dashboard').length;

void main() {
  test('model: loan book, totals, recent loans', () {
    final d = DashboardSummaryModel.fromJson(dashboardJson());
    expect([d.loanBook, d.principal, d.interest], [11000, 10000, 1000]);
    expect(
      [d.activeLoans, d.borrowers, d.borrowersWithLoans, d.upcomingDays],
      [1, 2, 1, 7],
    );
    expect([d.overdue.count, d.overdue.amount], [2, 4400]);
    expect(d.givenThisMonth.amount, 19500);
    expect(d.recentLoans.single.borrowerName, 'Sandeep');
    // Nothing sent → all zero, never a crash.
    expect(
      DashboardSummaryModel.fromJson(const {}),
      const DashboardSummaryModel(),
    );
  });

  test('HTTP: GET /dashboard; an answer without numbers is an error', () async {
    FlutterSecureStorage.setMockInitialValues({});
    var body = <String, dynamic>{
      'success': true,
      'data': {'dashboard': dashboardJson()},
    };
    final adapter = FakeAdapter((_) => (200, body));
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = DashboardRepositoryImpl(
      DioClient(storage: SecureStorage(), dio: dio),
    );
    expect((await repo.getSummary()).loanBook, 11000);
    expect(adapter.requests.last.path, '/dashboard');
    body = {'success': true, 'data': <String, dynamic>{}};
    expect(repo.getSummary(), throwsA(isA<ApiException>()));
  });

  group('Home', () {
    testWidgets('banner, badges, collections strip, this month, recent loan', (
      tester,
    ) async {
      await pumpHome(tester, HomeServer());
      expect(find.text('Loan book · still to collect'), findsOneWidget);
      expect(find.text('₹11,000'), findsOneWidget);
      expect(find.text('Interest etc.  '), findsOneWidget);
      expect(find.text('+₹15,300 collected this month'), findsOneWidget);
      expect(find.text('1 active'), findsOneWidget);

      await tester.scrollUntilVisible(
        find.text('Recent loans'),
        200,
        scrollable: homeList,
      );
      expect(find.text('Due today'), findsOneWidget);
      expect(find.text('₹4,400'), findsOneWidget);
      // Repeats removed (owner, 11 Dec 2026): no "Next 7 days" box, no "Due This Week" tile.
      expect(find.text('Next 7 days'), findsNothing);
      expect(find.text('Collected today ₹3,300 · 1 payment'), findsOneWidget);
      expect(find.text('₹19,500'), findsOneWidget); // given this month
      expect(find.text('1 with loans'), findsOneWidget);
      expect(find.text('Sandeep'), findsOneWidget);
      expect(find.text('2 EMIs late · ₹2,200 · 2 days'), findsOneWidget);
    });

    testWidgets('no Byaj Calculator tile and no Notifications icon; PDF / Excel opens', (tester) async {
      await pumpHome(tester, HomeServer());
      expect(find.text('Byaj Calculator'), findsNothing);
      expect(find.byTooltip('Notifications'), findsNothing);
      expect(find.byTooltip('Add borrower'), findsOneWidget);
      expect(find.byTooltip('Account'), findsOneWidget);
      await tester.tap(find.text('PDF / Excel'));
      await tester.pumpAndSettle();
      expect(find.text('Download reports'), findsOneWidget);
    });

    testWidgets('Graphs tile opens the pie page for this month', (tester) async {
      final adapter = await pumpHome(tester, HomeServer());
      await tester.tap(find.text('Graphs'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(AppBar, 'Graphs'), findsOneWidget);
      final now = DateTime.now();
      final ym = '${now.year}-${now.month.toString().padLeft(2, '0')}';
      expect(
        adapter.requests.where((r) => r.path == '/reports/monthly').last.queryParameters,
        {'month': ym},
      );
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.text('Loan book · still to collect'), findsOneWidget);
    });

    testWidgets('tile badges come from real counts', (tester) async {
      await pumpHome(tester, HomeServer());
      Finder badge(String tile, String n) => find.descendant(
        of: find
            .ancestor(of: find.text(tile), matching: find.byType(InkWell))
            .first,
        matching: find.text(n),
      );
      expect(badge('Collect Payment', '1'), findsOneWidget);
      expect(badge('Overdue', '2'), findsOneWidget);
      expect(badge('Approvals', '7'), findsOneWidget);
      expect(find.text('Due This Week'), findsNothing);
      for (final tile in ['Add Borrower', 'Collect Payment', 'Borrowers', 'Overdue', 'PDF / Excel', 'Reports', 'Graphs', 'Employees']) {
        expect(find.text(tile), findsWidgets, reason: tile);
      }
    });

    testWidgets('Approvals opens the list; Home reloads on the way back', (
      tester,
    ) async {
      final adapter = await pumpHome(tester, HomeServer());
      await tester.tap(find.text('Approvals'));
      await tester.pumpAndSettle();
      expect(find.text('Nothing is waiting for approval'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(dashboardCalls(adapter), 2);
    });

    testWidgets(
      'Late tile opens Collections on Late; Home reloads on the way back',
      (tester) async {
        final adapter = await pumpHome(tester, HomeServer());
        expect(dashboardCalls(adapter), 1);
        await tester.scrollUntilVisible(
          find.text('Late'),
          200,
          scrollable: homeList,
        );
        await tester.drag(homeList, const Offset(0, -150)); // clear of the bottom bar
        await tester.pumpAndSettle();
        await tester.tap(find.text('Late'));
        await tester.pumpAndSettle();
        expect(find.text('Overdue'), findsWidgets); // by-date screen (client req. #2)
        final asked = adapter.requests.lastWhere((r) => r.path == '/collections/dues');
        expect(asked.queryParameters['mode'], 'overdue');
        await tester.pageBack();
        await tester.pumpAndSettle();
        expect(dashboardCalls(adapter), 2);
      },
    );

    testWidgets('a recent loan opens its page (used to crash)', (tester) async {
      await pumpHome(tester, HomeServer());
      await tester.scrollUntilVisible(
        find.text('Sandeep'),
        200,
        scrollable: homeList,
      );
      await tester.drag(
        homeList,
        const Offset(0, -400),
      ); // out from under the bottom bar
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sandeep'));
      await tester.pumpAndSettle();
      expect(find.text('Still to collect'), findsOneWidget);
    });

    testWidgets('no loans yet: friendly line', (tester) async {
      await pumpHome(tester, HomeServer()..recent = []);
      await tester.scrollUntilVisible(
        find.text('No loans yet. Tap + below to give the first one.'),
        200,
        scrollable: homeList,
      );
      expect(
        find.text('No loans yet. Tap + below to give the first one.'),
        findsOneWidget,
      );
    });

    testWidgets('server error: message and Retry', (tester) async {
      final server = HomeServer()..dashboardStatus = 500;
      await pumpHome(tester, server);
      expect(find.text('Server is down'), findsOneWidget);
      server.dashboardStatus = 200;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('₹11,000'), findsOneWidget);
    });
  });
}
