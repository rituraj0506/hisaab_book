import 'package:flutter_test/flutter_test.dart';
import 'package:hisabbook/core/theme/app_theme.dart';

void main() {
  test('rupees uses Indian grouping', () {
    expect(AppTheme.rupees(500), '₹500');
    expect(AppTheme.rupees(50000), '₹50,000');
    expect(AppTheme.rupees(486500), '₹4,86,500');
    expect(AppTheme.rupees(12345678), '₹1,23,45,678');
  });
}
