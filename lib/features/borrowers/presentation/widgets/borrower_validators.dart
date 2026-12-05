import 'package:flutter/services.dart';

/// Form checks for the Add Borrower page. Same rules as the backend, so
/// mistakes are caught on the phone before anything is sent.
class BorrowerValidators {
  BorrowerValidators._();

  static final _mobile = RegExp(r'^[6-9]\d{9}$');
  static final _aadhaar = RegExp(r'^[2-9]\d{11}$');
  static final _pan = RegExp(r'^[A-Z]{3}[PCHFATBLJG][A-Z]\d{4}[A-Z]$');
  static final _pincode = RegExp(r'^[1-9]\d{5}$');

  static String? name(String? v) {
    final t = v?.trim() ?? '';
    if (t.length < 2) return 'Enter the borrower\'s full name';
    if (t.length > 100) return 'Name is too long';
    return null;
  }

  static String? mobile(String? v) => (v == null || !_mobile.hasMatch(v))
      ? 'Enter a valid 10-digit mobile number'
      : null;

  /// Optional. 12 digits, cannot start with 0/1, Verhoeff check digit.
  static String? aadhaar(String? v) {
    final digits = (v ?? '').replaceAll(' ', '');
    if (digits.isEmpty) return null;
    if (!_aadhaar.hasMatch(digits)) {
      return 'Aadhaar must be 12 digits and cannot start with 0 or 1';
    }
    if (!verhoeffValid(digits)) return 'This Aadhaar number is not valid';
    return null;
  }

  /// Optional. e.g. ABCPE1234F
  static String? pan(String? v) {
    final t = (v ?? '').trim().toUpperCase();
    if (t.isEmpty) return null;
    return _pan.hasMatch(t) ? null : 'Enter a valid PAN, e.g. ABCPE1234F';
  }

  static String? pincode(String? v) {
    final t = (v ?? '').trim();
    if (t.isEmpty) return null;
    return _pincode.hasMatch(t) ? null : 'Pincode must be 6 digits';
  }

  /// Optional free text with a length cap.
  static String? Function(String?) maxLength(int max, String label) =>
      (v) => (v != null && v.trim().length > max) ? '$label is too long' : null;

  static const _d = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
    [1, 2, 3, 4, 0, 6, 7, 8, 9, 5],
    [2, 3, 4, 0, 1, 7, 8, 9, 5, 6],
    [3, 4, 0, 1, 2, 8, 9, 5, 6, 7],
    [4, 0, 1, 2, 3, 9, 5, 6, 7, 8],
    [5, 9, 8, 7, 6, 0, 4, 3, 2, 1],
    [6, 5, 9, 8, 7, 1, 0, 4, 3, 2],
    [7, 6, 5, 9, 8, 2, 1, 0, 4, 3],
    [8, 7, 6, 5, 9, 3, 2, 1, 0, 4],
    [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
  ];
  static const _p = [
    [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
    [1, 5, 7, 6, 2, 8, 3, 0, 9, 4],
    [5, 8, 0, 3, 7, 9, 6, 1, 4, 2],
    [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
    [9, 4, 5, 3, 1, 2, 6, 8, 7, 0],
    [4, 2, 8, 6, 5, 7, 3, 9, 0, 1],
    [2, 7, 9, 3, 8, 0, 6, 4, 1, 5],
    [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
  ];

  /// Aadhaar's last digit is a Verhoeff checksum; catches most typos.
  static bool verhoeffValid(String digits) {
    var c = 0;
    final reversed = digits.split('').reversed.toList();
    for (var i = 0; i < reversed.length; i++) {
      c = _d[c][_p[i % 8][int.parse(reversed[i])]];
    }
    return c == 0;
  }
}

/// Shows Aadhaar as "1234 5678 9012" while typing.
class AadhaarInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) {
    final digits = newValue.text.replaceAll(RegExp(r'\D'), '');
    final capped = digits.length > 12 ? digits.substring(0, 12) : digits;
    final buf = StringBuffer();
    for (var i = 0; i < capped.length; i++) {
      if (i > 0 && i % 4 == 0) buf.write(' ');
      buf.write(capped[i]);
    }
    final text = buf.toString();
    return TextEditingValue(
      text: text,
      selection: TextSelection.collapsed(offset: text.length),
    );
  }
}

/// PAN in capitals while typing.
class UpperCaseInputFormatter extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(
    TextEditingValue oldValue,
    TextEditingValue newValue,
  ) => newValue.copyWith(text: newValue.text.toUpperCase());
}
