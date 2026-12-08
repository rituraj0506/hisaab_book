import 'dart:convert';

import 'package:dio/dio.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/api_end_point.dart';
import 'package:hisabbook/core/network/dio_client.dart';
import 'package:hisabbook/core/network/secure_storage.dart';
import 'package:hisabbook/features/auth/data/auth_repository_impl.dart';
import 'package:hisabbook/features/auth/data/models/user_model.dart';
import 'package:hisabbook/features/auth/presentation/widgets/auth_validators.dart';

import 'helpers/fake_adapter.dart';

Map<String, dynamic> userJson() => {
  'id': 'u1',
  'name': 'Ramesh Kumar',
  'mobile': '9876543210',
  'businessName': null,
  'role': 'owner',
};

Map<String, dynamic> session(String access, String refresh) => {
  'success': true,
  'message': 'ok',
  'data': {'user': userJson(), 'accessToken': access, 'refreshToken': refresh},
};

const unauthorized = (
  401,
  <String, dynamic>{'success': false, 'message': 'Please log in again'},
);

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late SecureStorage storage;
  late int unauthorizedCalls;

  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    storage = SecureStorage();
    unauthorizedCalls = 0;
  });

  (DioClient, FakeAdapter) build(
    (int, Map<String, dynamic>) Function(RequestOptions o) handler,
  ) {
    final adapter = FakeAdapter(handler);
    final dio = Dio(BaseOptions(baseUrl: 'http://test/api/v1'))
      ..httpClientAdapter = adapter;
    final client = DioClient(
      storage: storage,
      dio: dio,
      onUnauthorized: () => unauthorizedCalls++,
    );
    return (client, adapter);
  }

  group('register', () {
    test('sends camelCase body and saves the session', () async {
      final (client, adapter) = build((_) => (201, session('a1', 'r1')));
      final repo = AuthRepositoryImpl(client: client, storage: storage);

      final user = await repo.register(
        name: 'Ramesh Kumar',
        mobile: '9876543210',
        password: 'Test@1234',
        businessName: '   ',
      );

      expect(user.name, 'Ramesh Kumar');
      expect(adapter.paths, [ApiEndPoint.register]);
      expect(adapter.requests.single.data, {
        'name': 'Ramesh Kumar',
        'mobile': '9876543210',
        'password': 'Test@1234',
      }); // blank business name is not sent
      expect(await storage.accessToken, 'a1');
      expect(await storage.refreshToken, 'r1');
      expect(await repo.currentUser(), user);
    });

    test('duplicate mobile shows the server message', () async {
      final (client, _) = build(
        (_) => (
          409,
          {
            'success': false,
            'message': 'This mobile number is already registered',
          },
        ),
      );
      final repo = AuthRepositoryImpl(client: client, storage: storage);

      await expectLater(
        repo.register(
          name: 'Ramesh',
          mobile: '9876543210',
          password: 'Test@1234',
        ),
        throwsA(
          isA<ApiException>()
              .having((e) => e.statusCode, 'status', 409)
              .having(
                (e) => e.message,
                'message',
                'This mobile number is already registered',
              ),
        ),
      );
      expect(await storage.accessToken, isNull);
    });
  });

  group('login', () {
    test('saves tokens and user', () async {
      final (client, _) = build((_) => (200, session('a1', 'r1')));
      final repo = AuthRepositoryImpl(client: client, storage: storage);

      await repo.login(mobile: '9876543210', password: 'Test@1234');

      expect(await storage.accessToken, 'a1');
      expect((await repo.currentUser())?.mobile, '9876543210');
    });

    test('wrong password: error shown, no refresh tried, no session', () async {
      final (client, adapter) = build(
        (_) => (
          401,
          {'success': false, 'message': 'Mobile number or password is wrong'},
        ),
      );
      final repo = AuthRepositoryImpl(client: client, storage: storage);

      await expectLater(
        repo.login(mobile: '9876543210', password: 'nope'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'Mobile number or password is wrong',
          ),
        ),
      );
      expect(adapter.paths, [ApiEndPoint.login]);
      expect(unauthorizedCalls, 0);
      expect(await storage.accessToken, isNull);
    });

    test('validation error shows the first field message', () async {
      final (client, _) = build(
        (_) => (
          400,
          {
            'success': false,
            'message': 'Please check the highlighted fields',
            'errors': [
              {
                'field': 'body.mobile',
                'message': 'Enter a valid 10-digit mobile number',
              },
            ],
          },
        ),
      );
      final repo = AuthRepositoryImpl(client: client, storage: storage);

      await expectLater(
        repo.login(mobile: '123', password: 'x'),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'Enter a valid 10-digit mobile number',
          ),
        ),
      );
    });
  });

  group('token refresh', () {
    test('expired access token is refreshed and the request retried', () async {
      await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
      final (client, adapter) = build((o) {
        if (o.path == ApiEndPoint.refreshToken) {
          return (200, session('new', 'r-new'));
        }
        final auth = o.headers['Authorization'];
        return auth == 'Bearer new'
            ? (
                200,
                {
                  'success': true,
                  'data': {'user': userJson()},
                },
              )
            : unauthorized;
      });

      final body = await client.get<Map<String, dynamic>>(ApiEndPoint.me);

      expect(body['success'], true);
      expect(adapter.paths, [
        ApiEndPoint.me,
        ApiEndPoint.refreshToken,
        ApiEndPoint.me,
      ]);
      expect(adapter.requests[1].data, {'refreshToken': 'r-old'});
      expect(await storage.accessToken, 'new');
      expect(await storage.refreshToken, 'r-new');
      expect(unauthorizedCalls, 0);
    });

    test('several 401s at once share one refresh', () async {
      await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
      final (client, adapter) = build((o) {
        if (o.path == ApiEndPoint.refreshToken) {
          return (200, session('new', 'r-new'));
        }
        return o.headers['Authorization'] == 'Bearer new'
            ? (200, {'success': true})
            : unauthorized;
      });

      await Future.wait([
        client.get<dynamic>(ApiEndPoint.me),
        client.get<dynamic>(ApiEndPoint.borrowers),
      ]);

      expect(
        adapter.paths.where((p) => p == ApiEndPoint.refreshToken).length,
        1,
      );
    });

    test(
      'refresh rejected: session cleared and app told to show login',
      () async {
        await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
        await storage.saveUser(jsonEncode(userJson()));
        final (client, _) = build((_) => unauthorized);

        await expectLater(
          client.get<dynamic>(ApiEndPoint.me),
          throwsA(
            isA<ApiException>().having((e) => e.statusCode, 'status', 401),
          ),
        );
        expect(unauthorizedCalls, 1);
        expect(await storage.accessToken, isNull);
        expect(await storage.user, isNull);
      },
    );

    test('refresh with no internet: error says so, still logged in', () async {
      await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
      await storage.saveUser(jsonEncode(userJson()));
      final (client, _) = build((o) {
        if (o.path == ApiEndPoint.refreshToken) {
          throw DioException(
            requestOptions: o,
            type: DioExceptionType.connectionError,
          );
        }
        return unauthorized;
      });
      await expectLater(
        client.get<dynamic>(ApiEndPoint.me),
        throwsA(
          isA<ApiException>().having(
            (e) => e.message,
            'message',
            'Cannot reach the server. Check your internet connection.',
          ),
        ),
      );
      expect(unauthorizedCalls, 0);
      expect(await storage.refreshToken, 'r-old');
      expect(await storage.user, isNotNull);
    });

    test('refresh hits a server error (500) or the limit (429): still logged in', () async {
      for (final status in [500, 502, 429]) {
        await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
        final (client, _) = build((o) => o.path == ApiEndPoint.refreshToken
            ? (status, <String, dynamic>{'success': false, 'message': 'Busy $status'})
            : unauthorized);
        await expectLater(
          client.get<dynamic>(ApiEndPoint.me),
          throwsA(isA<ApiException>().having((e) => e.message, 'message', 'Busy $status')),
        );
        expect(unauthorizedCalls, 0, reason: '$status');
        expect(await storage.refreshToken, 'r-old');
      }
    });

    test('refresh refused with 403 (account disabled): signs out', () async {
      await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
      final (client, _) = build((o) => o.path == ApiEndPoint.refreshToken
          ? (403, <String, dynamic>{'success': false, 'message': 'This account is disabled'})
          : unauthorized);
      await expectLater(client.get<dynamic>(ApiEndPoint.me), throwsA(anything));
      expect(unauthorizedCalls, 1);
      expect(await storage.accessToken, isNull);
    });

    test('refresh answer without a token: signs out', () async {
      await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
      final (client, _) = build((o) => o.path == ApiEndPoint.refreshToken
          ? (200, <String, dynamic>{'success': true, 'data': <String, dynamic>{}})
          : unauthorized);
      await expectLater(client.get<dynamic>(ApiEndPoint.me), throwsA(anything));
      expect(unauthorizedCalls, 1);
    });

    test('new token also refused on retry: signs out (no loop)', () async {
      await storage.saveTokens(accessToken: 'old', refreshToken: 'r-old');
      final (client, adapter) = build((o) => o.path == ApiEndPoint.refreshToken
          ? (200, session('new', 'r-new'))
          : unauthorized);
      await expectLater(client.get<dynamic>(ApiEndPoint.me), throwsA(anything));
      expect(adapter.paths, [ApiEndPoint.me, ApiEndPoint.refreshToken, ApiEndPoint.me]);
      expect(unauthorizedCalls, 1);
    });

    test('no refresh token: signs out without calling refresh', () async {
      await storage.saveTokens(accessToken: 'old');
      final (client, adapter) = build((_) => unauthorized);

      await expectLater(client.get<dynamic>(ApiEndPoint.me), throwsA(anything));
      expect(adapter.paths, [ApiEndPoint.me]);
      expect(unauthorizedCalls, 1);
    });
  });

  group('logout', () {
    test('sends the refresh token and clears the phone', () async {
      await storage.saveTokens(accessToken: 'a1', refreshToken: 'r1');
      final (client, adapter) = build((_) => (200, {'success': true}));
      final repo = AuthRepositoryImpl(client: client, storage: storage);

      await repo.logout();

      expect(adapter.paths, [ApiEndPoint.logout]);
      expect(adapter.requests.single.data, {'refreshToken': 'r1'});
      expect(await storage.accessToken, isNull);
    });

    test('still signs out on the phone if the server fails', () async {
      await storage.saveTokens(accessToken: 'a1', refreshToken: 'r1');
      final (client, _) = build(
        (_) => (500, {'success': false, 'message': 'down'}),
      );
      final repo = AuthRepositoryImpl(client: client, storage: storage);

      await repo.logout();

      expect(await storage.accessToken, isNull);
      expect(await repo.currentUser(), isNull);
    });
  });

  group('UserModel', () {
    test('reads a user saved by the old app version (business_name)', () {
      final u = UserModel.fromJson({
        'id': 1,
        'name': 'Ramesh',
        'mobile': '9876543210',
        'business_name': 'Ramesh Traders',
      });
      expect(u.businessName, 'Ramesh Traders');
      expect(u.displayName, 'Ramesh Traders');
    });

    test('display name falls back to the person name', () {
      const u = UserModel(id: '1', name: 'Ramesh', mobile: '9876543210');
      expect(u.displayName, 'Ramesh');
    });
  });

  group('AuthValidators (same rules as backend)', () {
    test('mobile', () {
      expect(AuthValidators.mobile('9876543210'), isNull);
      expect(AuthValidators.mobile('5876543210'), isNotNull); // must start 6-9
      expect(AuthValidators.mobile('987654321'), isNotNull);
    });

    test('new password length 8-72', () {
      expect(AuthValidators.newPassword('1234567'), isNotNull);
      expect(AuthValidators.newPassword('12345678'), isNull);
      expect(AuthValidators.newPassword('x' * 73), isNotNull);
    });

    test('name', () {
      expect(AuthValidators.name(' A '), isNotNull);
      expect(AuthValidators.name('Ramesh'), isNull);
    });
  });
}
