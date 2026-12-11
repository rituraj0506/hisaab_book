// Back button everywhere: the app never lands on "Page not found".
// (Before: the app started at /home with a hidden "/" page under it, so Back on
// Home — e.g. on the Reports tab — showed "Page not found".)
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/presentation/cubits/auth_cubit.dart';
import 'package:hisabbook/features/borrowers/data/borrowers_repository_impl.dart';
import 'package:hisabbook/features/borrowers/domain/borrowers_repository.dart';
import 'package:hisabbook/features/collections/data/collections_repository_impl.dart';
import 'package:hisabbook/features/collections/domain/collections_repository.dart';
import 'package:hisabbook/features/dashboard/data/dashboard_repository_impl.dart';
import 'package:hisabbook/features/dashboard/domain/dashboard_repository.dart';
import 'package:hisabbook/features/loans/data/loans_repository_impl.dart';
import 'package:hisabbook/features/loans/domain/loans_repository.dart';
import 'package:hisabbook/features/payments/data/payments_repository_impl.dart';
import 'package:hisabbook/features/payments/domain/payments_repository.dart';
import 'package:hisabbook/features/reports/data/reports_repository_impl.dart';
import 'package:hisabbook/features/reports/domain/reports_repository.dart';
import 'package:hisabbook/main.dart';

import 'dashboard_test.dart' show HomeServer;
import 'helpers/fake_adapter.dart';

/// Times the app asked Android to close it (Back on the first page).
int appClosed = 0;

Future<void> pumpApp(WidgetTester tester, {required bool loggedIn}) async {
  FlutterSecureStorage.setMockInitialValues({});
  tester.view.physicalSize = const Size(1080, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  appClosed = 0;
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'SystemNavigator.pop') appClosed++;
    return null;
  });
  addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, null));

  final storage = SecureStorage();
  final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))..httpClientAdapter = FakeAdapter(HomeServer().call);
  final client = DioClient(storage: storage, dio: dio);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<DashboardRepository>(create: (_) => DashboardRepositoryImpl(client)),
        RepositoryProvider<BorrowersRepository>(create: (_) => BorrowersRepositoryImpl(client)),
        RepositoryProvider<LoansRepository>(create: (_) => LoansRepositoryImpl(client)),
        RepositoryProvider<PaymentsRepository>(create: (_) => PaymentsRepositoryImpl(client)),
        RepositoryProvider<CollectionsRepository>(create: (_) => CollectionsRepositoryImpl(client)),
        RepositoryProvider<ReportsRepository>(create: (_) => ReportsRepositoryImpl(client)),
      ],
      child: BlocProvider(
        create: (_) => AuthCubit(AuthRepositoryImpl(client: client, storage: storage)),
        child: HisabBookApp(loggedIn: loggedIn),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

/// The phone's Back button.
Future<void> back(WidgetTester tester) async {
  await tester.binding.handlePopRoute();
  await tester.pumpAndSettle();
}

final notFound = find.textContaining(RegExp('not found|not available'));
Finder tab(String label) => find.descendant(of: find.byType(BottomAppBar).evaluate().isEmpty
    ? find.byType(Scaffold).first
    : find.byType(BottomAppBar), matching: find.text(label));

void main() {
  testWidgets('logged in: Home is the only page underneath nothing', (tester) async {
    await pumpApp(tester, loggedIn: true);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    expect(nav.canPop(), isFalse);
  });

  testWidgets('Back on the Reports tab goes to the Home tab, not "Page not found"', (tester) async {
    await pumpApp(tester, loggedIn: true);
    await tester.tap(find.text('Reports').last); // bottom bar
    await tester.pumpAndSettle();
    expect(find.text('Profit'), findsWidgets);

    await back(tester);
    expect(notFound, findsNothing);
    expect(find.text('Loan book · still to collect'), findsOneWidget); // Home tab
    expect(appClosed, 0);
  });

  testWidgets('Back on Borrowers and Loans tabs also goes to Home first', (tester) async {
    await pumpApp(tester, loggedIn: true);
    for (final label in ['Borrowers', 'Loans']) {
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
      await back(tester);
      expect(notFound, findsNothing);
      expect(find.text('Loan book · still to collect'), findsOneWidget);
    }
    expect(appClosed, 0);
  });

  testWidgets('Back on the Home tab closes the app (no blank / not-found page)', (tester) async {
    await pumpApp(tester, loggedIn: true);
    await back(tester);
    expect(appClosed, 1);
    expect(notFound, findsNothing);
  });

  testWidgets('Download reports page: Back returns to the Reports tab', (tester) async {
    await pumpApp(tester, loggedIn: true);
    await tester.tap(find.text('Reports').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Download'));
    await tester.pumpAndSettle();
    expect(find.text('Download reports'), findsOneWidget);

    await back(tester);
    expect(find.text('Download reports'), findsNothing);
    expect(find.text('Profit'), findsWidgets); // still on the Reports tab
    expect(notFound, findsNothing);
    expect(appClosed, 0);
  });

  testWidgets('Collections from Home: Back returns to Home', (tester) async {
    await pumpApp(tester, loggedIn: true);
    await tester.tap(find.text('Collect Payment'));
    await tester.pumpAndSettle();
    expect(find.text('Collect payment'), findsWidgets);
    await back(tester);
    expect(find.text('Loan book · still to collect'), findsOneWidget);
    expect(notFound, findsNothing);
  });

  testWidgets('logged out: Back on Login closes the app', (tester) async {
    await pumpApp(tester, loggedIn: false);
    expect(find.text('Sign in'), findsWidgets);
    // Owner, 5 Dec 2026: no "encrypted and backed up" claim on Login for now.
    expect(find.textContaining('encrypted'), findsNothing);
    expect(find.textContaining('backed up'), findsNothing);
    final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
    expect(nav.canPop(), isFalse);
    await back(tester);
    expect(appClosed, 1);
    expect(notFound, findsNothing);
  });

  testWidgets('an unknown page name is never a dead end', (tester) async {
    await pumpApp(tester, loggedIn: true);
    tester.state<NavigatorState>(find.byType(Navigator).first).pushNamed('/no-such-page');
    await tester.pumpAndSettle();
    expect(find.text('This page is not available.'), findsOneWidget);
    await tester.tap(find.text('Go to Home'));
    await tester.pumpAndSettle();
    expect(find.text('This page is not available.'), findsNothing);
  });
}
