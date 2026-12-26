// Step 10 (Flutter) — Portfolio at Risk on the Reports tab.
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/routes/app_routes.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/loans/domain/loans_repository.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';
import 'package:hisabbook/features/reports/data/models/par_models.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/features/reports/presentation/cubits/par_cubit.dart';
import 'package:hisabbook/features/reports/presentation/cubits/reports_cubit.dart';
import 'package:hisabbook/features/reports/presentation/pages/par_view.dart';
import 'package:hisabbook/features/reports/presentation/pages/reports_page.dart';

import 'helpers/fake_adapter.dart';
import 'helpers/fake_payments_repository.dart';
import 'kamai_test.dart' show FakeReportsRepository, parJson;
import 'loan_create_test.dart' show FakeLoansRepository;
import 'loan_view_test.dart' show saved, savedJson;

Future<FakeReportsRepository> pumpPar(
  WidgetTester tester, [
  FakeReportsRepository? repo,
]) async {
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  final r = repo ?? FakeReportsRepository();
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<ReportsRepository>.value(value: r),
        RepositoryProvider<LoansRepository>.value(
          value: FakeLoansRepository()
            ..saved.addAll([
              for (final id in ['1', '2', '3', '4']) saved(savedJson(id: id)),
            ]),
        ),
        RepositoryProvider<PaymentsRepository>.value(
          value: FakePaymentsRepository(loanAfter: (_) => saved(savedJson())),
        ),
      ],
      child: MultiBlocProvider(
        providers: [
          BlocProvider(create: (_) => ReportsCubit(r)..load()),
          BlocProvider(create: (_) => ParCubit(r)),
        ],
        child: MaterialApp(
          theme: AppTheme.light,
          onGenerateRoute: AppRoutes.onGenerateRoute,
          home: const Scaffold(body: ReportsPage()),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  await tester.tap(find.text('Risk (PAR)'));
  await tester.pumpAndSettle();
  return r;
}

final _list = find.byType(Scrollable).first;

void main() {
  test('model and % text', () {
    final p = ParReport.fromJson(parJson());
    expect([p.bookAmount, p.bookCount], [1100000, 4]);
    expect(p.levels.map((l) => l.percent), [60, 30, 10]);
    expect(p.buckets, hasLength(6));
    expect(p.items.map((i) => i.days), [100, 45, 10]);
    expect([pct(60), pct(50.2), pct(0)], ['60%', '50.2%', '0%']);
  });

  test('HTTP: GET /reports/par with bucket and search', () async {
    FlutterSecureStorage.setMockInitialValues({});
    final adapter = FakeAdapter(
      (_) => (
        200,
        {
          'success': true,
          'data': {'par': parJson()},
        },
      ),
    );
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final repo = ReportsRepositoryImpl(
      DioClient(storage: SecureStorage(), dio: dio),
    );
    expect((await repo.par()).bookCount, 4);
    expect(adapter.requests.last.path, '/reports/par');
    expect(adapter.requests.last.queryParameters, isEmpty);
    await repo.par(bucket: '31-60', search: ' mah ');
    expect(adapter.requests.last.queryParameters, {
      'bucket': '31-60',
      'search': 'mah',
    });
  });

  group('Risk (PAR) tab', () {
    testWidgets(
      'book, PAR 1+ / 30+ / 90+, buckets, late loans most days first',
      (tester) async {
        final repo = await pumpPar(tester);
        expect(repo.parCalls, hasLength(1)); // loaded when opened
        expect(find.text('PAR 1+'), findsOneWidget);
        expect(find.text('60%'), findsOneWidget);
        expect(find.text('30%'), findsOneWidget);
        expect(find.text('10%'), findsOneWidget);
        expect(find.text('1–30 days'), findsOneWidget);
        await tester.scrollUntilVisible(
          find.text('Dinesh'),
          200,
          scrollable: _list,
        );
        expect(find.text('100 days late · ₹55,000 late'), findsOneWidget);
        expect(find.text('Ramesh'), findsNothing); // not late
      },
    );

    testWidgets(
      'tap a bucket: only its loans; tap again (or All late) to clear',
      (tester) async {
        final repo = await pumpPar(tester);
        await tester.tap(find.byKey(const ValueKey('par-bucket-current')));
        await tester.pumpAndSettle();
        expect(repo.parCalls.last, ('current', ''));
        await tester.scrollUntilVisible(
          find.text('Loans · Not late'),
          200,
          scrollable: _list,
        );
        await tester.scrollUntilVisible(
          find.text('Ramesh'),
          200,
          scrollable: _list,
        );
        expect(find.text('Not late'), findsWidgets);
        await tester.tap(find.text('All late'));
        await tester.pumpAndSettle();
        expect(repo.parCalls.last, (null, ''));
      },
    );

    testWidgets('search narrows the list', (tester) async {
      final repo = await pumpPar(tester);
      await tester.scrollUntilVisible(
        find.byType(TextField),
        200,
        scrollable: _list,
      );
      await tester.enterText(find.byType(TextField), 'mah');
      await tester.pumpAndSettle(const Duration(milliseconds: 500));
      expect(repo.parCalls.last, (null, 'mah'));
      await tester.scrollUntilVisible(
        find.text('Mahesh'),
        200,
        scrollable: _list,
      );
      expect(find.text('Suresh'), findsNothing);
    });

    testWidgets('tap a late loan: opens it, reloads on the way back', (
      tester,
    ) async {
      final repo = await pumpPar(tester);
      await tester.scrollUntilVisible(
        find.text('Suresh'),
        200,
        scrollable: _list,
      );
      await tester.ensureVisible(find.text('Suresh'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Suresh'));
      await tester.pumpAndSettle();
      expect(find.text('Still to collect'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(repo.parCalls, hasLength(2));
    });

    testWidgets('error: message and Try again; back to Kamai keeps working', (
      tester,
    ) async {
      final repo = FakeReportsRepository()
        ..parFailWith = ApiException('Server is down', statusCode: 500);
      await pumpPar(tester, repo);
      expect(find.text('Server is down'), findsOneWidget);
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.text('PAR 30+'), findsOneWidget);
      await tester.tap(find.text('Profit'));
      await tester.pumpAndSettle();
      expect(find.text('Profit by month'), findsOneWidget);
    });
  });
}
