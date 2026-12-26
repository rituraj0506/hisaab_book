// Employee panel, Feature 1: the lender's Employees page, and what an employee
// sees after logging in (own password first, then their own home).
import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/routes/app_routes.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/data/models/user_model.dart';
import 'package:hisabbook/features/auth/presentation/cubits/auth_cubit.dart';
import 'package:hisabbook/features/auth/presentation/pages/login_page.dart';
import 'package:hisabbook/features/employees/data/employees_repository_impl.dart';
import 'package:hisabbook/features/employees/domain/employees_repository.dart';
import 'package:hisabbook/features/employees/presentation/widgets/employee_login_dialog.dart';
import 'package:hisabbook/features/staff/data/staff_repository_impl.dart';
import 'package:hisabbook/features/staff/domain/staff_repository.dart';
import 'package:hisabbook/features/staff/presentation/pages/staff_home_page.dart';

import 'helpers/fake_adapter.dart';

Map<String, dynamic> employeeJson({
  String id = 'e1',
  String name = 'Suresh Kumar',
  bool active = true,
  bool mustChange = false,
}) => {
  'id': id,
  'name': name,
  'mobile': '9876543210',
  'designation': 'Collection agent',
  'address': null,
  'joinedOn': '2026-12-01',
  'active': active,
  'mustChangePassword': mustChange,
  'lastLoginAt': null,
};

Map<String, dynamic> staffUser({required bool mustChange}) => {
  'id': 'e1',
  'name': 'Suresh Kumar',
  'mobile': '9876543210',
  'businessName': null,
  'role': 'employee',
  'designation': 'Collection agent',
  'mustChangePassword': mustChange,
};

const emptyHome = {
  'permissions': {'overview': true, 'collectPayment': true, 'overdue': true},
  'borrowers': 0,
  'overview': {
    'dueToday': {'count': 0, 'amount': 0},
    'late': {'count': 0, 'amount': 0},
    'collectedToday': {'count': 0, 'amount': 0},
  },
};

(int, Map<String, dynamic>) ok(Map<String, dynamic> data) =>
    (200, {'success': true, 'message': 'ok', 'data': data});

/// Taps something further down the form.
Future<void> tapLow(WidgetTester tester, Finder finder) async {
  await tester.ensureVisible(finder);
  await tester.pumpAndSettle();
  await tester.tap(finder);
}

void main() {
  late SecureStorage storage;
  late FakeAdapter adapter;
  late AuthCubit auth;

  Future<void> pump(
    WidgetTester tester,
    (int, Map<String, dynamic>) Function(RequestOptions o) server, {
    required String route,
    Map<String, dynamic>? user,
  }) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    FlutterSecureStorage.setMockInitialValues({});
    storage = SecureStorage();
    adapter = FakeAdapter(server);
    final client = DioClient(
      storage: storage,
      dio: Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
        ..httpClientAdapter = adapter,
    );
    auth = AuthCubit(AuthRepositoryImpl(client: client, storage: storage));
    if (user != null) {
      await storage.saveTokens(accessToken: 'a', refreshToken: 'r');
      await storage.saveUser(jsonEncode(user));
      await auth.checkSession();
    }
    await tester.pumpWidget(
      MultiRepositoryProvider(
        providers: [
          RepositoryProvider<EmployeesRepository>(
            create: (_) => EmployeesRepositoryImpl(client),
          ),
          RepositoryProvider<StaffRepository>(
            create: (_) => StaffRepositoryImpl(client),
          ),
        ],
        child: BlocProvider.value(
          value: auth,
          child: MaterialApp(
            theme: AppTheme.light,
            initialRoute: route,
            onGenerateInitialRoutes: AppRoutes.initialRoutes,
            onGenerateRoute: AppRoutes.onGenerateRoute,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  group('lender: Employees page', () {
    testWidgets('no employees yet; add one; the login is shown to share', (
      tester,
    ) async {
      final items = <Map<String, dynamic>>[];
      final shared = <String>[];
      final realShare = EmployeeLoginDialog.shareText;
      EmployeeLoginDialog.shareText = (t) async => shared.add(t);
      addTearDown(() => EmployeeLoginDialog.shareText = realShare);
      await pump(tester, route: AppRoutes.employees, (o) {
        if (o.method == 'POST') {
          items.add(employeeJson(mustChange: true));
          return ok({'employee': items.last, 'password': 'Akf-1234-abcd'});
        }
        return ok({'items': items});
      });
      expect(find.text('No employees yet'), findsOneWidget);

      await tester.tap(find.text('Add employee'));
      await tester.pumpAndSettle();
      await tapLow(tester, find.text('Add and make login')); // nothing typed
      await tester.pumpAndSettle();
      expect(find.text('Enter the name'), findsOneWidget);
      expect(find.text('Enter a valid 10-digit mobile number'), findsOneWidget);

      await tester.enterText(
        find.byKey(const Key('employee-name')),
        ' Suresh Kumar ',
      );
      await tester.enterText(
        find.byKey(const Key('employee-mobile')),
        '9876543210',
      );
      await tester.enterText(
        find.byKey(const Key('employee-designation')),
        'Collection agent',
      );
      // Typing scrolls the form to the field; let that finish first.
      await tester.pumpAndSettle();
      expect(find.text('Please fix the highlighted fields'), findsNothing);
      await tapLow(tester, find.byKey(const Key('permission-addBorrower')));
      await tester.pump();
      await tapLow(tester, find.text('Add and make login'));
      await tester.pumpAndSettle();

      final sent = adapter.requests.singleWhere((r) => r.method == 'POST');
      final today = DateTime.now().toIso8601String().substring(0, 10);
      expect(sent.data, {
        'name': 'Suresh Kumar',
        'mobile': '9876543210',
        'designation': 'Collection agent',
        'joinedOn': today,
        'permissions': {
          'overview': true,
          'collectPayment': true,
          'overdue': true,
          'addBorrower': true, // switched on above
          'downloadReports': false,
        },
      });
      expect(find.text('Login for Suresh Kumar'), findsOneWidget);
      expect(find.text('Akf-1234-abcd'), findsOneWidget);
      await tester.tapAt(const Offset(5, 5)); // outside: must not close
      await tester.pumpAndSettle();
      expect(find.text('Akf-1234-abcd'), findsOneWidget);

      await tester.tap(find.text('Share login'));
      expect(shared.single, contains('Mobile: 9876543210'));
      expect(shared.single, contains('Temporary password: Akf-1234-abcd'));

      await tester.tap(find.text('Done'));
      await tester.pumpAndSettle();
      expect(find.text('Suresh Kumar'), findsOneWidget);
      expect(find.text('First login pending'), findsOneWidget);
    });

    testWidgets('the server refuses the mobile: said in the form, text kept', (
      tester,
    ) async {
      await pump(
        tester,
        route: AppRoutes.employees,
        (o) => o.method == 'POST'
            ? (
                409,
                {
                  'success': false,
                  'message': 'This mobile number already has an account.',
                },
              )
            : ok({'items': <dynamic>[]}),
      );
      await tester.tap(find.text('Add employee'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('employee-name')), 'Suresh');
      await tester.enterText(
        find.byKey(const Key('employee-mobile')),
        '9876543210',
      );
      await tapLow(tester, find.text('Add and make login'));
      await tester.pumpAndSettle();
      expect(
        find.text('This mobile number already has an account.'),
        findsOneWidget,
      );
      expect(find.text('Suresh'), findsNWidgets(2)); // field and card
    });

    testWidgets('form: card follows, designation chip, leaving asks first', (
      tester,
    ) async {
      await pump(
        tester,
        route: AppRoutes.employees,
        (_) => ok({'items': <dynamic>[]}),
      );
      await tester.tap(find.text('Add employee'));
      await tester.pumpAndSettle();
      expect(find.text('Employee name'), findsOneWidget);
      expect(find.text('3 of 5 features on'), findsOneWidget);
      await tapLow(tester, find.text('Field officer'));
      await tapLow(tester, find.byKey(const Key('permission-overdue')));
      await tester.pumpAndSettle();
      expect(find.text('+91 ·····  ·  Field officer'), findsOneWidget);
      expect(find.text('2 of 5 features on'), findsOneWidget);

      await tapLow(tester, find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Keep editing'));
      await tester.pumpAndSettle();
      expect(find.text('Add and make login'), findsOneWidget);
      await tester.tap(find.byTooltip('Back'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Discard'));
      await tester.pumpAndSettle();
      expect(find.text('No employees yet'), findsOneWidget);
    });

    testWidgets('edit sends every field; a cleared one as null', (
      tester,
    ) async {
      await pump(
        tester,
        route: AppRoutes.employees,
        (o) => o.method == 'PATCH'
            ? ok({'employee': employeeJson()})
            : ok({
                'items': [employeeJson()],
              }),
      );
      await tester.tap(find.text('Suresh Kumar'));
      await tester.pumpAndSettle();
      expect(find.text('Never'), findsOneWidget); // last login
      expect(find.text('Collections'), findsOneWidget);
      await tester.tap(find.text('Edit details'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('employee-designation')), '');
      await tapLow(tester, find.text('Save changes'));
      await tester.pumpAndSettle();
      final sent = adapter.requests.singleWhere((r) => r.method == 'PATCH');
      expect(sent.path, '/employees/e1');
      expect(sent.data, {
        'name': 'Suresh Kumar',
        'mobile': '9876543210',
        'designation': null,
        'address': null,
        'joinedOn': '2026-12-01',
        'permissions': {
          'overview': true,
          'collectPayment': true,
          'overdue': true,
          'addBorrower': false,
          'downloadReports': false,
        },
      });
    });

    testWidgets('turn off asks first; then the chip changes; turn on again', (
      tester,
    ) async {
      var active = true;
      await pump(tester, route: AppRoutes.employees, (o) {
        if (o.path.endsWith('/disable')) active = false;
        if (o.path.endsWith('/enable')) active = true;
        final e = employeeJson(active: active);
        return o.method == 'POST'
            ? ok({'employee': e})
            : ok({
                'items': [e],
              });
      });
      Future<void> tap(String text) async {
        await tester.tap(find.text(text).last);
        await tester.pumpAndSettle();
      }

      await tap('Suresh Kumar');
      await tap('Turn off login');
      await tap('Cancel');
      expect(adapter.requests.where((r) => r.method == 'POST'), isEmpty);

      await tap('Suresh Kumar');
      await tap('Turn off login');
      await tap('Turn off');
      expect(find.text('Login off'), findsOneWidget);

      await tap('Suresh Kumar');
      expect(find.text('Reset password'), findsNothing);
      await tap('Turn on login');
      expect(find.text('Active'), findsOneWidget);
    });

    testWidgets('reset password shows the new login; an error is said', (
      tester,
    ) async {
      var fail = true;
      await pump(tester, route: AppRoutes.employees, (o) {
        if (o.method != 'POST') {
          return ok({
            'items': [employeeJson()],
          });
        }
        return fail
            ? (500, {'success': false, 'message': 'Server is down'})
            : ok({'employee': employeeJson(), 'password': 'Akf-9999-wxyz'});
      });
      Future<void> reset() async {
        await tester.tap(find.text('Suresh Kumar'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset password'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Reset'));
        await tester.pumpAndSettle();
      }

      await reset();
      expect(find.text('Server is down'), findsOneWidget);
      fail = false;
      await reset();
      expect(find.text('Akf-9999-wxyz'), findsOneWidget);
    });
  });

  group('employee login', () {
    testWidgets(
      'first login: own password, then the employee home; no lender request',
      (tester) async {
        await pump(tester, route: AppRoutes.login, (o) {
          if (o.path == '/staff/home') return ok({'home': emptyHome});
          final done = o.path == '/auth/change-password';
          return ok({
            'user': staffUser(mustChange: !done),
            'accessToken': done ? 'a2' : 'a1',
            'refreshToken': done ? 'r2' : 'r1',
          });
        });
        await tester.enterText(find.byType(TextFormField).at(0), '9876543210');
        await tester.enterText(
          find.byType(TextFormField).at(1),
          'Akf-1234-abcd',
        );
        await tester.tap(find.text('Login'));
        await tester.pumpAndSettle();
        expect(find.text('Set your own password'), findsOneWidget);
        expect(find.byType(StaffHomePage), findsNothing);

        await tester.enterText(
          find.byKey(const Key('current-password')),
          'Akf-1234-abcd',
        );
        await tester.enterText(
          find.byKey(const Key('new-password')),
          'MyOwn@1234',
        );
        await tester.enterText(
          find.byKey(const Key('again-password')),
          'MyOwn@1234',
        );
        await tester.tap(find.text('Save password'));
        await tester.pumpAndSettle();

        expect(find.byType(StaffHomePage), findsOneWidget);
        expect(find.text('Suresh Kumar'), findsOneWidget);
        expect(find.text('Collection agent'), findsOneWidget);
        expect(
          find.textContaining('No borrowers assigned yet'),
          findsOneWidget,
        );
        expect(find.text('Reports'), findsNothing);
        expect(adapter.paths, [
          '/auth/login',
          '/auth/change-password',
          '/staff/home',
        ]);
        expect(await storage.accessToken, 'a2');
      },
    );

    testWidgets('app opened again: straight to the employee home; logout', (
      tester,
    ) async {
      await pump(
        tester,
        (_) => ok({'home': emptyHome}),
        route: AppRoutes.home,
        user: staffUser(mustChange: false),
      );
      expect(find.byType(StaffHomePage), findsOneWidget);
      expect(adapter.paths, ['/staff/home']);

      await tester.tap(find.byTooltip('Account'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Logout'));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, 'Logout'));
      await tester.pumpAndSettle();
      expect(find.byType(LoginPage), findsOneWidget);
      expect(adapter.paths, ['/staff/home', '/auth/logout']);
    });

    testWidgets('app closed before setting the password: asked again', (
      tester,
    ) async {
      await pump(
        tester,
        (_) => ok({}),
        route: AppRoutes.home,
        user: staffUser(mustChange: true),
      );
      expect(find.text('Set your own password'), findsOneWidget);
    });

    test('a user saved by an older app version is a lender', () {
      final user = UserModel.fromJson({
        'id': '1',
        'name': 'Ramesh',
        'mobile': '9876543210',
      });
      expect(user.isEmployee, isFalse);
      expect(user.mustChangePassword, isFalse);
      expect(UserModel.fromJson(user.toJson()), user);
    });
  });
}
