import 'dart:convert';

import '../../../core/network/api_end_point.dart';
import '../../../core/network/dio_client.dart';
import '../../../core/network/secure_storage.dart';
import '../domain/auth_repository.dart';
import 'models/user_model.dart';

/// Talks to the backend's /auth API. Responses look like
/// {success, message, data: {user, accessToken, refreshToken}}.
class AuthRepositoryImpl implements AuthRepository {
  AuthRepositoryImpl({required this._client, required this._storage});

  final DioClient _client;
  final SecureStorage _storage;

  @override
  Future<UserModel> register({
    required String name,
    required String mobile,
    required String password,
    String? businessName,
  }) async {
    final body = await _client.post<Map<String, dynamic>>(
      ApiEndPoint.register,
      data: {
        'name': name,
        'mobile': mobile,
        'password': password,
        if (businessName != null && businessName.trim().isNotEmpty)
          'businessName': businessName.trim(),
      },
    );
    return _saveSession(body);
  }

  @override
  Future<UserModel> login({
    required String mobile,
    required String password,
  }) async {
    final body = await _client.post<Map<String, dynamic>>(
      ApiEndPoint.login,
      data: {'mobile': mobile, 'password': password},
    );
    return _saveSession(body);
  }

  @override
  Future<UserModel?> currentUser() async {
    final raw = await _storage.user;
    if (raw == null || !await _storage.isLoggedIn) return null;
    try {
      return UserModel.fromJson(jsonDecode(raw) as Map<String, dynamic>);
    } on Object {
      // Saved data is unreadable: treat as signed out.
      await _storage.clear();
      return null;
    }
  }

  @override
  Future<void> logout() async {
    final refreshToken = await _storage.refreshToken;
    if (refreshToken != null) {
      try {
        await _client.post<dynamic>(
          ApiEndPoint.logout,
          data: {'refreshToken': refreshToken},
        );
      } on Object {
        // Sign out on this phone even if the server call fails.
      }
    }
    await _storage.clear();
  }

  @override
  Future<UserModel> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final body = await _client.post<Map<String, dynamic>>(
      ApiEndPoint.changePassword,
      data: {'currentPassword': currentPassword, 'newPassword': newPassword},
    );
    return _saveSession(body);
  }

  Future<UserModel> _saveSession(Map<String, dynamic> body) async {
    final data = body['data'] as Map<String, dynamic>;
    final user = UserModel.fromJson(data['user'] as Map<String, dynamic>);
    await _storage.saveTokens(
      accessToken: data['accessToken'] as String,
      refreshToken: data['refreshToken'] as String?,
    );
    await _storage.saveUser(jsonEncode(user.toJson()));
    return user;
  }
}
