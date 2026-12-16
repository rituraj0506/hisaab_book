import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/network/api_end_point.dart';

void main() {
  // The free server needs 30–50 s to wake up; a 20 s wait failed the first
  // request and could lose a refresh answer, logging the user out (16 Dec 2026).
  test('requests wait long enough for the server to wake up', () {
    expect(ApiEndPoint.connectTimeout, greaterThanOrEqualTo(const Duration(seconds: 60)));
    expect(ApiEndPoint.receiveTimeout, greaterThanOrEqualTo(const Duration(seconds: 60)));
  });
}
