/// Form checks that match the backend's rules, so most mistakes are caught
/// before a request is sent.
class AuthValidators {
  AuthValidators._();

  static final _mobile = RegExp(r'^[6-9]\d{9}$');

  static String? mobile(String? v) => (v == null || !_mobile.hasMatch(v))
      ? 'Enter a valid 10-digit mobile number'
      : null;

  static String? name(String? v) {
    final t = v?.trim() ?? '';
    if (t.length < 2) return 'Enter your name';
    if (t.length > 100) return 'Name is too long';
    return null;
  }

  /// Password for a new account (bcrypt allows at most 72 characters).
  static String? newPassword(String? v) {
    final t = v ?? '';
    if (t.length < 8) return 'Password must be at least 8 characters';
    if (t.length > 72) return 'Password must be at most 72 characters';
    return null;
  }

  static String? loginPassword(String? v) =>
      (v == null || v.isEmpty) ? 'Enter your password' : null;
}
