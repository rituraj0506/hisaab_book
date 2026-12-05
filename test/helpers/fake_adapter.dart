import 'dart:convert';
import 'dart:typed_data';

import 'package:dio/dio.dart';

/// A fake server: each request is answered by [handler] and recorded.
class FakeAdapter implements HttpClientAdapter {
  FakeAdapter(this.handler);

  final (int, Map<String, dynamic>) Function(RequestOptions o) handler;
  final requests = <RequestOptions>[];

  @override
  Future<ResponseBody> fetch(
    RequestOptions options,
    Stream<Uint8List>? requestStream,
    Future<void>? cancelFuture,
  ) async {
    requests.add(options);
    final (status, body) = handler(options);
    return ResponseBody.fromString(
      jsonEncode(body),
      status,
      headers: {
        Headers.contentTypeHeader: [Headers.jsonContentType],
      },
    );
  }

  @override
  void close({bool force = false}) {}

  List<String> get paths => requests.map((r) => r.path).toList();
}
