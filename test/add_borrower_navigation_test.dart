import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/api_end_point.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/routes/app_routes.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/presentation/cubits/auth_cubit.dart';
import 'package:hisabbook/features/borrowers/data/borrowers_repository_impl.dart';
import 'package:hisabbook/features/borrowers/domain/borrowers_repository.dart';
import 'package:hisabbook/features/dashboard/data/dashboard_repository_impl.dart';
import 'package:hisabbook/features/dashboard/domain/dashboard_repository.dart';
import 'package:hisabbook/features/loans/data/loans_repository_impl.dart';
import 'package:hisabbook/features/loans/domain/loans_repository.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';

import 'helpers/fake_adapter.dart';

const addPageSubtitle = 'Open a new khata in under a minute';

/// Fake backend: starts with no borrowers; POST /borrowers saves one.
(int, Map<String, dynamic>) server(RequestOptions o) {
  if (o.path == ApiEndPoint.borrowers && o.method == 'POST') {
    final body = o.data as Map<String, dynamic>;
    return (
      201,
      {
        'success': true,
        'data': {
          'borrower': {
            'id': 'b1',
            'name': body['name'],
            'mobile': body['mobile'],
            'loans': {'activeCount': 0, 'totalOutstanding': 0},
          },
        },
      },
    );
  }
  return (
    200,
    {
      'success': true,
      'data': {'items': <dynamic>[], 'nextCursor': null},
    },
  );
}

Future<void> pumpHome(WidgetTester tester) async {
  FlutterSecureStorage.setMockInitialValues({});
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);

  final storage = SecureStorage();
  final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
    ..httpClientAdapter = FakeAdapter(server);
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
        RepositoryProvider<ReportsRepository>(
          create: (_) => ReportsRepositoryImpl(client),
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
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('dashboard "Add Borrower" tile opens the Add Borrower page', (
    tester,
  ) async {
    await pumpHome(tester);

    await tester.tap(find.text('Add Borrower'));
    await tester.pumpAndSettle();

    expect(find.text(addPageSubtitle), findsOneWidget);
  });

  testWidgets('dashboard header person+ icon opens the Add Borrower page', (
    tester,
  ) async {
    await pumpHome(tester);

    await tester.tap(find.byTooltip('Add borrower'));
    await tester.pumpAndSettle();

    expect(find.text(addPageSubtitle), findsOneWidget);
  });

  testWidgets(
    'empty Borrowers tab -> add first borrower -> shows in the list',
    (tester) async {
      await pumpHome(tester);
      await tester.tap(find.text('Borrowers').first); // dashboard tile
      await tester.pumpAndSettle();

      expect(find.text('No borrowers yet'), findsOneWidget);

      await tester.tap(find.text('Add borrower'));
      await tester.pumpAndSettle();
      expect(find.text(addPageSubtitle), findsOneWidget);

      final fields = find.byType(TextFormField);
      await tester.enterText(fields.at(0), 'Rakesh Kumar');
      await tester.enterText(fields.at(1), '9876543210');
      await tester.tap(find.text('Save Borrower'));
      await tester.pumpAndSettle();

      expect(find.text(addPageSubtitle), findsNothing); // back on the list
      expect(find.text('No borrowers yet'), findsNothing);
      expect(find.text('Rakesh Kumar'), findsOneWidget);
      expect(find.text('Rakesh Kumar added'), findsOneWidget); // snackbar
    },
  );
}
