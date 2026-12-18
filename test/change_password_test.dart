// Change password from the Account sheet (owner, 18 Dec 2026).
import 'package:dio/dio.dart';
import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/core/theme/app_theme.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/presentation/cubits/auth_cubit.dart';
import 'package:hisabbook/features/dashboard/presentation/widgets/account_sheet.dart';

import 'auth_test.dart' show session;
import 'helpers/fake_adapter.dart';

void main() {
  late SecureStorage storage;
  late FakeAdapter adapter;
  late bool wrongPassword;
  var unauthorized = 0;

  Future<void> pump(WidgetTester tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    storage = SecureStorage();
    await storage.saveTokens(accessToken: 'old-a', refreshToken: 'old-r');
    wrongPassword = false;
    unauthorized = 0;
    adapter = FakeAdapter((o) {
      if (o.path == '/auth/change-password') {
        if (wrongPassword) {
          return (
            400,
            {
              'success': false,
              'message': 'Current password is wrong',
              'code': 'WRONG_PASSWORD',
            },
          );
        }
        return (200, session('new-a', 'new-r'));
      }
      return (404, {'success': false, 'message': 'Not found'});
    });
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final client = DioClient(
      storage: storage,
      dio: dio,
      onUnauthorized: () => unauthorized++,
    );
    final cubit = AuthCubit(
      AuthRepositoryImpl(client: client, storage: storage),
    );
    await tester.pumpWidget(
      BlocProvider.value(
        value: cubit,
        child: MaterialApp(
          theme: AppTheme.light,
          home: Scaffold(
            body: Builder(
              builder: (c) => TextButton(
                onPressed: () => AccountSheet.show(c),
                child: const Text('Account'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Account'));
    await tester.pumpAndSettle();
  }

  Future<void> fill(
    WidgetTester tester,
    String current,
    String next,
    String again,
  ) async {
    await tester.enterText(find.byKey(const Key('current-password')), current);
    await tester.enterText(find.byKey(const Key('new-password')), next);
    await tester.enterText(find.byKey(const Key('again-password')), again);
    await tester.tap(find.widgetWithText(FilledButton, 'Change password'));
    await tester.pumpAndSettle();
  }

  testWidgets('"Change password" sits above Logout and opens the sheet', (
    tester,
  ) async {
    await pump(tester);
    final change = tester.getTopLeft(
      find.byKey(const Key('account-change-password')),
    );
    final logout = tester.getTopLeft(find.text('Logout'));
    expect(change.dy, lessThan(logout.dy));
    await tester.tap(find.byKey(const Key('account-change-password')));
    await tester.pumpAndSettle();
    expect(
      find.text('Other phones using this account will be logged out.'),
      findsOneWidget,
    );
  });

  testWidgets('checked on the phone first: short, same as now, not matching', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('account-change-password')));
    await tester.pumpAndSettle();

    await fill(tester, 'Secret@123', 'short', 'short');
    expect(find.text('Use at least 8 characters'), findsOneWidget);
    await fill(tester, 'Secret@123', 'Secret@123', 'Secret@123');
    expect(
      find.text('Choose a password different from the current one'),
      findsOneWidget,
    );
    await fill(tester, 'Secret@123', 'NewSecret@456', 'NewSecret@45');
    expect(find.text('The new passwords do not match'), findsOneWidget);
    expect(adapter.paths, isEmpty); // nothing sent
  });

  testWidgets('wrong current password: shown under it, still logged in', (
    tester,
  ) async {
    await pump(tester);
    await tester.tap(find.byKey(const Key('account-change-password')));
    await tester.pumpAndSettle();
    wrongPassword = true;
    await fill(tester, 'Wrong@1234', 'NewSecret@456', 'NewSecret@456');
    expect(find.text('Current password is wrong'), findsOneWidget);
    expect(unauthorized, 0);
    expect(await storage.accessToken, 'old-a');
  });

  testWidgets(
    'changed: the new tokens are kept on this phone and a message shows',
    (tester) async {
      await pump(tester);
      await tester.tap(find.byKey(const Key('account-change-password')));
      await tester.pumpAndSettle();
      await fill(tester, 'Secret@123', 'NewSecret@456', 'NewSecret@456');

      final sent = adapter.requests.single;
      expect(sent.path, '/auth/change-password');
      expect(sent.data, {
        'currentPassword': 'Secret@123',
        'newPassword': 'NewSecret@456',
      });
      expect(await storage.accessToken, 'new-a');
      expect(await storage.refreshToken, 'new-r');
      expect(
        find.text('Password changed. Other phones are logged out.'),
        findsOneWidget,
      );
      expect(
        find.byKey(const Key('current-password')),
        findsNothing,
      ); // sheet closed
    },
  );
}
