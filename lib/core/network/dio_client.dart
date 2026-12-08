import 'dart:developer' as developer;

import 'package:dio/dio.dart';
import 'package:flutter/foundation.dart';

import 'api_end_point.dart';
import 'secure_storage.dart';

/// Error shown to the user; built from any Dio failure.
class ApiException implements Exception {
  ApiException(this.message, {this.statusCode, this.code, this.data});

  final String message;
  final int? statusCode;

  /// Machine-readable reason from the server, e.g. BORROWER_DELETED.
  final String? code;

  /// Extra details the server sent with the error (shape depends on [code]).
  final Map<String, dynamic>? data;

  factory ApiException.fromDio(DioException e) {
    switch (e.type) {
      case DioExceptionType.connectionTimeout:
      case DioExceptionType.receiveTimeout:
      case DioExceptionType.sendTimeout:
        return ApiException('Server is taking too long. Please try again.');
      case DioExceptionType.connectionError:
        return ApiException(
          'Cannot reach the server. Check your internet connection.',
        );
      case DioExceptionType.badResponse:
        final body = e.response?.data;
        return ApiException(
          _serverMessage(body) ??
              'Something went wrong (${e.response?.statusCode}).',
          statusCode: e.response?.statusCode,
          code: body is Map && body['code'] is String
              ? body['code'] as String
              : null,
          data: body is Map && body['data'] is Map<String, dynamic>
              ? body['data'] as Map<String, dynamic>
              : null,
        );
      default:
        return ApiException(
          _serverMessage(e.response?.data) ?? 'Something went wrong.',
        );
    }
  }

  /// Backend errors look like {success:false, message, errors:[{field,message}]}.
  /// The first field error is the most useful thing to show the user.
  static String? _serverMessage(Object? body) {
    if (body is! Map) return null;
    final errors = body['errors'];
    if (errors is List && errors.isNotEmpty) {
      final first = errors.first;
      if (first is Map && first['message'] is String) {
        return first['message'] as String;
      }
    }
    final message = body['message'];
    return message is String ? message : null;
  }

  @override
  String toString() => message;
}

/// Single Dio instance for the app: base URL, auth header, debug logging and
/// automatic token refresh.
///
/// When a request fails with 401, the client swaps the refresh token for a new
/// token pair once and retries the request. Only when the server *refuses* the
/// refresh (401 / 403, or there is no refresh token) does it clear the stored
/// session and call [onUnauthorized] so the app shows the login page. If the
/// refresh cannot be done right now (no internet, server error, too many tries)
/// the user stays logged in and sees that error instead.
class DioClient {
  DioClient({required this._storage, this.onUnauthorized, Dio? dio}) {
    _dio =
        dio ??
        Dio(
          BaseOptions(
            baseUrl: ApiEndPoint.baseUrl,
            connectTimeout: ApiEndPoint.connectTimeout,
            receiveTimeout: ApiEndPoint.receiveTimeout,
            headers: {'Accept': 'application/json'},
          ),
        );
    // A separate Dio for the refresh call, so it never runs our interceptor.
    _refreshDio = Dio(_dio.options.copyWith())
      ..httpClientAdapter = _dio.httpClientAdapter;

    _dio.interceptors.add(
      InterceptorsWrapper(
        onRequest: (options, handler) async {
          final token = await _storage.accessToken;
          if (token != null) options.headers['Authorization'] = 'Bearer $token';
          handler.next(options);
        },
        onError: _onError,
      ),
    );
    if (kDebugMode) {
      // Headers are not logged so tokens never appear in logs.
      _dio.interceptors.add(
        LogInterceptor(
          requestHeader: false,
          requestBody: true,
          responseBody: true,
          logPrint: (o) => developer.log(o.toString(), name: 'HTTP'),
        ),
      );
    }
  }

  final SecureStorage _storage;
  final void Function()? onUnauthorized;
  late final Dio _dio;
  late final Dio _refreshDio;

  /// Shared so several requests failing at once trigger only one refresh.
  Future<_Refresh>? _refreshing;

  static const _retriedKey = 'hb_retried';

  Future<T> get<T>(String path, {Map<String, dynamic>? query}) =>
      _send(() => _dio.get(path, queryParameters: query));

  /// [headers]: extra request headers, e.g. `Idempotency-Key` so a retried
  /// "save" never creates the same thing twice.
  Future<T> post<T>(
    String path, {
    Object? data,
    Map<String, String>? headers,
  }) => _send(
    () => _dio.post(
      path,
      data: data,
      options: headers == null ? null : Options(headers: headers),
    ),
  );

  Future<T> put<T>(String path, {Object? data}) =>
      _send(() => _dio.put(path, data: data));

  Future<T> patch<T>(String path, {Object? data}) =>
      _send(() => _dio.patch(path, data: data));

  Future<T> delete<T>(String path) => _send(() => _dio.delete(path));

  Future<T> _send<T>(Future<Response<dynamic>> Function() request) async {
    try {
      final response = await request();
      return response.data as T;
    } on DioException catch (e) {
      throw ApiException.fromDio(e);
    }
  }

  Future<void> _onError(
    DioException error,
    ErrorInterceptorHandler handler,
  ) async {
    final options = error.requestOptions;
    final isAuthCall = ApiEndPoint.noRefreshPaths.contains(options.path);
    if (error.response?.statusCode != 401 || isAuthCall) {
      return handler.next(error);
    }

    if (options.extra[_retriedKey] != true) {
      final refresh = await _refreshSession();
      if (refresh.error != null) {
        // Could not refresh right now: keep the session, show this error.
        return handler.next(refresh.error!);
      }
      if (refresh.ok) {
        try {
          options.extra[_retriedKey] = true;
          options.headers['Authorization'] =
              'Bearer ${await _storage.accessToken}';
          return handler.resolve(await _dio.fetch<dynamic>(options));
        } on DioException catch (retryError) {
          return handler.next(retryError);
        }
      }
    }

    // No refresh token, refresh rejected, or the retry was rejected too:
    // the session is over.
    await _storage.clear();
    onUnauthorized?.call();
    handler.next(error);
  }

  Future<_Refresh> _refreshSession() =>
      _refreshing ??= _doRefresh().whenComplete(() => _refreshing = null);

  Future<_Refresh> _doRefresh() async {
    final refreshToken = await _storage.refreshToken;
    if (refreshToken == null) return _Refresh.refused;
    try {
      final response = await _refreshDio.post<Map<String, dynamic>>(
        ApiEndPoint.refreshToken,
        data: {'refreshToken': refreshToken},
      );
      final data = response.data?['data'];
      if (data is! Map || data['accessToken'] is! String) {
        return _Refresh.refused;
      }
      await _storage.saveTokens(
        accessToken: data['accessToken'] as String,
        refreshToken: data['refreshToken'] as String?,
      );
      return _Refresh.done;
    } on DioException catch (e) {
      final status = e.response?.statusCode;
      // The server said no: the session is really over.
      if (status == 401 || status == 403) return _Refresh.refused;
      // No internet, timeout, 5xx, 429 …: try again later, stay logged in.
      return _Refresh(error: e);
    }
  }
}

/// Result of one refresh try: done, refused (log out), or failed for now ([error]).
class _Refresh {
  const _Refresh({this.ok = false, this.error});

  static const done = _Refresh(ok: true);
  static const refused = _Refresh();

  final bool ok;
  final DioException? error;
}
