// Module 1 (login / account) in the app: the login and register screens,
// opening the app logged in or not, session expiry, logout, and what happens
// when refreshing the session fails for reasons other than "logged out".
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/api_end_point.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/domain/auth_repository.dart';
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
import 'package:hisabbook/main.dart' show HisabBookApp;

import 'auth_test.dart' show session, userJson;
import 'dashboard_test.dart' show HomeServer;
import 'helpers/fake_adapter.dart';

/// A fake server: /auth/* answered here, everything else like the Home tests.
class AppServer {
  final home = HomeServer();

  /// Answer for login / register; null = success.
  (int, Map<String, dynamic>)? authAnswer;

  /// When set, every non-auth call gets 401 until a refresh succeeds.
  bool tokenExpired = false;

  /// What /auth/refresh does: 'ok', '401', '500', 'offline'.
  String refresh = 'ok';

  (int, Map<String, dynamic>) call(RequestOptions o) {
    switch (o.path) {
      case ApiEndPoint.login:
      case ApiEndPoint.register:
        return authAnswer ?? (200, session('a1', 'r1'));
      case ApiEndPoint.logout:
        return (200, {'success': true});
      case ApiEndPoint.refreshToken:
        switch (refresh) {
          case 'offline':
            throw DioException(
              requestOptions: o,
              type: DioExceptionType.connectionError,
            );
          case '500':
            return (500, {'success': false, 'message': 'Server is down'});
          case '429':
            return (429, {'success': false, 'message': 'Too many attempts'});
          case '401':
            return (401, {'success': false, 'message': 'Session expired'});
        }
        tokenExpired = false;
        return (200, session('a2', 'r2'));
    }
    if (tokenExpired) {
      return (401, {'success': false, 'message': 'Session expired'});
    }
    return home.call(o);
  }
}

late SecureStorage storage;
late FakeAdapter adapter;
late AuthCubit cubit;

Future<void> pumpApp(
  WidgetTester tester,
  AppServer server, {
  bool loggedIn = false,
  double width = 1080,
}) async {
  tester.view.physicalSize = Size(width, 2400);
  tester.view.devicePixelRatio = 2.75;
  addTearDown(tester.view.reset);
  FlutterSecureStorage.setMockInitialValues(
    loggedIn
        ? {
            'access_token': 'a1',
            'refresh_token': 'r1',
            'user_json': jsonEncode(userJson()),
          }
        : {},
  );
  storage = SecureStorage();
  adapter = FakeAdapter(server.call);
  final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
    ..httpClientAdapter = adapter;
  final client = DioClient(
    storage: storage,
    dio: dio,
    onUnauthorized: () => cubit.sessionExpired(),
  );
  final repo = AuthRepositoryImpl(client: client, storage: storage);
  cubit = AuthCubit(repo);
  await tester.runAsync(cubit.checkSession);
  await tester.pumpWidget(
    MultiRepositoryProvider(
      providers: [
        RepositoryProvider<AuthRepository>.value(value: repo),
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
      ],
      child: BlocProvider.value(
        value: cubit,
        child: HisabBookApp(
          loggedIn: cubit.state.status == AuthStatus.authenticated,
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

final mobileField = find.widgetWithText(TextFormField, 'Mobile number');
final passwordField = find.widgetWithText(TextFormField, 'Password');
final loginButton = find.widgetWithText(FilledButton, 'Login');
const homeMarker = 'Loan book · still to collect';

void main() {
  group('open the app', () {
    testWidgets('nothing saved → login page', (tester) async {
      await pumpApp(tester, AppServer());
      expect(mobileField, findsOneWidget);
      expect(find.text(homeMarker), findsNothing);
    });

    testWidgets('saved session → straight to Home, no login', (tester) async {
      await pumpApp(tester, AppServer(), loggedIn: true);
      expect(find.text(homeMarker), findsOneWidget);
      expect(adapter.paths, isNot(contains(ApiEndPoint.login)));
    });

    testWidgets('saved user data unreadable → login page, phone cleared', (
      tester,
    ) async {
      FlutterSecureStorage.setMockInitialValues({
        'access_token': 'a1',
        'user_json': '{broken',
      });
      final s = SecureStorage();
      final c = AuthCubit(
        AuthRepositoryImpl(
          client: DioClient(storage: s),
          storage: s,
        ),
      );
      await tester.runAsync(c.checkSession);
      expect(c.state.status, AuthStatus.unauthenticated);
      expect(await tester.runAsync(() => s.accessToken), isNull);
    });
  });

  group('login page', () {
    testWidgets('empty form: both fields complain, nothing sent', (
      tester,
    ) async {
      await pumpApp(tester, AppServer());
      await tester.tap(loginButton);
      await tester.pumpAndSettle();
      expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);
      expect(find.text('Enter your password'), findsOneWidget);
      expect(adapter.paths, isEmpty);
    });

    testWidgets('mobile box takes digits only, at most 10', (tester) async {
      await pumpApp(tester, AppServer());
      await tester.enterText(mobileField, '+91 98765-432109999');
      await tester.pump();
      final text = tester
          .widget<EditableText>(
            find.descendant(of: mobileField, matching: find.byType(EditableText)),
          )
          .controller
          .text;
      expect(text, matches(RegExp(r'^\d{1,10}$')));
    });

    testWidgets('eye button shows and hides the password', (tester) async {
      await pumpApp(tester, AppServer());
      bool hidden() => tester
          .widget<EditableText>(
            find.descendant(of: passwordField, matching: find.byType(EditableText)),
          )
          .obscureText;
      expect(hidden(), isTrue);
      await tester.tap(find.byTooltip('Show password'));
      await tester.pump();
      expect(hidden(), isFalse);
      await tester.tap(find.byTooltip('Hide password'));
      await tester.pump();
      expect(hidden(), isTrue);
    });

    testWidgets('wrong password: server message shown, stays on login', (
      tester,
    ) async {
      final server = AppServer()
        ..authAnswer = (
          401,
          {'success': false, 'message': 'Mobile number or password is wrong'},
        );
      await pumpApp(tester, server);
      await tester.enterText(mobileField, '9876543210');
      await tester.enterText(passwordField, 'Wrong@123');
      await tester.tap(loginButton);
      await tester.pumpAndSettle();
      expect(find.text('Mobile number or password is wrong'), findsOneWidget);
      expect(mobileField, findsOneWidget);
      expect(await tester.runAsync(() => storage.accessToken), isNull);
      // No refresh attempt for a failed login.
      expect(adapter.paths, [ApiEndPoint.login]);
    });

    testWidgets('too many tries (429): the server message is shown', (
      tester,
    ) async {
      final server = AppServer()
        ..authAnswer = (
          429,
          {
            'success': false,
            'message': 'Too many attempts. Please try again in 15 minutes.',
          },
        );
      await pumpApp(tester, server);
      await tester.enterText(mobileField, '9876543210');
      await tester.enterText(passwordField, 'Secret@123');
      await tester.tap(loginButton);
      await tester.pumpAndSettle();
      expect(
        find.text('Too many attempts. Please try again in 15 minutes.'),
        findsOneWidget,
      );
    });

    testWidgets('right password: Home opens; Back does not return to login', (
      tester,
    ) async {
      await pumpApp(tester, AppServer());
      await tester.enterText(mobileField, '9876543210');
      await tester.enterText(passwordField, 'Secret@123');
      await tester.tap(loginButton);
      await tester.pumpAndSettle();
      expect(find.text(homeMarker), findsOneWidget);
      expect(adapter.requests.first.data, {
        'mobile': '9876543210',
        'password': 'Secret@123',
      });
      expect(await tester.runAsync(() => storage.accessToken), 'a1');
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      expect(nav.canPop(), isFalse);
    });

    testWidgets('"Create account" opens register; its back arrow returns', (
      tester,
    ) async {
      await pumpApp(tester, AppServer());
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
      expect(find.widgetWithText(TextFormField, 'Your name'), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(mobileField, findsOneWidget);
    });
  });

  group('register page', () {
    Future<void> openRegister(WidgetTester tester, AppServer server) async {
      await pumpApp(tester, server);
      await tester.tap(find.text('Create account'));
      await tester.pumpAndSettle();
    }

    Finder field(String label) => find.widgetWithText(TextFormField, label);
    Finder createButton() => find.widgetWithText(FilledButton, 'Create account');

    Future<void> fill(
      WidgetTester tester, {
      String name = 'Ramesh',
      String mobile = '9876543210',
      String password = 'Secret@123',
      String confirm = 'Secret@123',
      String business = '',
    }) async {
      await tester.enterText(field('Your name'), name);
      await tester.enterText(field('Business name (optional)'), business);
      await tester.enterText(field('Mobile number'), mobile);
      await tester.enterText(field('Password'), password);
      await tester.enterText(field('Confirm password'), confirm);
      await tester.ensureVisible(createButton());
      await tester.tap(createButton());
      await tester.pumpAndSettle();
    }

    // BUG-3 (fixed): "Already have an account? Login" was one Row and
    // overflowed on a normal phone with large text; now a Wrap like login.
    testWidgets(
      'fits a normal phone (no overflow)',
      (tester) async {
        await pumpApp(tester, AppServer());
        await tester.tap(find.text('Create account'));
        await tester.pumpAndSettle();
        expect(tester.takeException(), isNull);
      },
    );

    testWidgets('empty form: every required field complains, nothing sent', (
      tester,
    ) async {
      await openRegister(tester, AppServer());
      await tester.ensureVisible(createButton());
      await tester.tap(createButton());
      await tester.pumpAndSettle();
      expect(find.text('Enter your name'), findsOneWidget);
      expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);
      expect(find.text('Password must be at least 8 characters'), findsOneWidget);
      expect(adapter.paths, isEmpty);
    });

    testWidgets('passwords that do not match: stopped before sending', (
      tester,
    ) async {
      await openRegister(tester, AppServer());
      await fill(tester, confirm: 'Secret@124');
      expect(adapter.paths, isEmpty);
      expect(find.textContaining('match'), findsOneWidget);
    });

    testWidgets('number already registered: server message, stays here', (
      tester,
    ) async {
      final server = AppServer()
        ..authAnswer = (
          409,
          {'success': false, 'message': 'This mobile number is already registered'},
        );
      await openRegister(tester, server);
      await fill(tester);
      expect(
        find.text('This mobile number is already registered'),
        findsOneWidget,
      );
      expect(field('Your name'), findsOneWidget);
    });

    testWidgets('all fine: account made, Home opens, business name sent trimmed', (
      tester,
    ) async {
      await openRegister(tester, AppServer());
      await fill(tester, business: '  RK Finance ');
      expect(find.text(homeMarker), findsOneWidget);
      expect(adapter.requests.first.data, {
        'name': 'Ramesh',
        'mobile': '9876543210',
        'password': 'Secret@123',
        'businessName': 'RK Finance',
      });
    });
  });

  group('session', () {
    testWidgets('token expired, refresh works: user never notices', (
      tester,
    ) async {
      final server = AppServer();
      await pumpApp(tester, server, loggedIn: true);
      server.tokenExpired = true;
      await tester.fling(
        find.byType(Scrollable).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(find.text(homeMarker), findsOneWidget);
      expect(adapter.paths, contains(ApiEndPoint.refreshToken));
      expect(await tester.runAsync(() => storage.accessToken), 'a2');
    });

    testWidgets('logged out elsewhere (refresh 401): back to login, phone cleared', (
      tester,
    ) async {
      final server = AppServer();
      await pumpApp(tester, server, loggedIn: true);
      server
        ..tokenExpired = true
        ..refresh = '401';
      await tester.fling(
        find.byType(Scrollable).first,
        const Offset(0, 400),
        1000,
      );
      await tester.pumpAndSettle();
      expect(mobileField, findsOneWidget);
      expect(await tester.runAsync(() => storage.accessToken), isNull);
    });

    // BUG-1 (fixed): a refresh that fails because the phone is offline, the
    // server is down, or the rate limit hit, used to log the user out. Only a
    // refresh the server *refuses* (401 / 403) may do that.
    for (final why in ['offline', '500', '429']) {
      testWidgets(
        'refresh fails ($why): stays logged in, can try again',
        (tester) async {
          final server = AppServer();
          await pumpApp(tester, server, loggedIn: true);
          server
            ..tokenExpired = true
            ..refresh = why;
          await tester.fling(
            find.byType(Scrollable).first,
            const Offset(0, 400),
            1000,
          );
          await tester.pumpAndSettle();
          expect(mobileField, findsNothing, reason: 'should not log out');
          expect(await tester.runAsync(() => storage.refreshToken), 'r1');
          expect(cubit.state.status, AuthStatus.authenticated);
          // Internet back: the next pull refreshes and carries on.
          server.refresh = 'ok';
          await tester.fling(
            find.byType(Scrollable).first,
            const Offset(0, 400),
            1000,
          );
          await tester.pumpAndSettle();
          expect(find.text(homeMarker), findsOneWidget);
          expect(await tester.runAsync(() => storage.accessToken), 'a2');
        },
      );
    }
  });

  group('logout', () {
    Future<void> openAccount(WidgetTester tester) async {
      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Logout').last);
      await tester.pumpAndSettle();
    }

    testWidgets('Cancel keeps you logged in', (tester) async {
      await pumpApp(tester, AppServer(), loggedIn: true);
      await openAccount(tester);
      expect(find.text('Logout?'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(find.text(homeMarker), findsOneWidget);
      expect(adapter.paths, isNot(contains(ApiEndPoint.logout)));
    });

    testWidgets('Logout: server told, phone cleared, login page; Back stays', (
      tester,
    ) async {
      await pumpApp(tester, AppServer(), loggedIn: true);
      await openAccount(tester);
      await tester.tap(find.widgetWithText(FilledButton, 'Logout'));
      await tester.pumpAndSettle();
      expect(mobileField, findsOneWidget);
      final out = adapter.requests.lastWhere(
        (r) => r.path == ApiEndPoint.logout,
      );
      expect(out.data, {'refreshToken': 'r1'});
      expect(await tester.runAsync(() => storage.accessToken), isNull);
      expect(await tester.runAsync(() => storage.user), isNull);
      final nav = tester.state<NavigatorState>(find.byType(Navigator).first);
      expect(nav.canPop(), isFalse);
    });
  });

  // Owner, 8 Dec 2026: hide "Forgot password?" until the reset flow exists.
  testWidgets('login page: no "Forgot password?" for now', (tester) async {
    await pumpApp(tester, AppServer());
    expect(find.text('Forgot password?'), findsNothing);
    expect(loginButton, findsOneWidget);
  });

  // BUG-2 (found in Module 1): "Forgot password?" is a button that does nothing.
  // Next phase: bring the button back with a real reset, then un-skip this.
  testWidgets('"Forgot password?" tells the user what to do', (tester) async {
    await pumpApp(tester, AppServer());
    await tester.tap(find.text('Forgot password?'));
    await tester.pumpAndSettle();
    expect(
      find.byType(SnackBar).evaluate().isNotEmpty ||
          find.byType(AlertDialog).evaluate().isNotEmpty,
      isTrue,
      reason: 'tapping it should show some help',
    );
  }, skip: true); // BUG-2: owner decided — next phase (password reset)
}
