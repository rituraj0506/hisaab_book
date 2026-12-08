/// Rupee amounts in words, Indian style (thousand, lakh, crore), for receipts:
/// 4400 → "Four thousand four hundred rupees only";
/// 100000.5 → "One lakh rupees and fifty paise only".
String rupeesInWords(num amount) {
  final paiseTotal = (amount.abs() * 100).round();
  final rupees = paiseTotal ~/ 100;
  final paise = paiseTotal % 100;
  final buffer = StringBuffer();
  if (rupees == 0 && paise == 0) return 'Zero rupees only';
  if (rupees > 0) {
    buffer.write('${_indian(rupees)} ${rupees == 1 ? 'rupee' : 'rupees'}');
  }
  if (paise > 0) {
    if (rupees > 0) buffer.write(' and ');
    // One paisa, two paise (BUG-16).
    buffer.write('${_belowHundred(paise)} ${paise == 1 ? 'paisa' : 'paise'}');
  }
  buffer.write(' only');
  final text = buffer.toString();
  return text[0].toUpperCase() + text.substring(1);
}

const _ones = [
  '',
  'one',
  'two',
  'three',
  'four',
  'five',
  'six',
  'seven',
  'eight',
  'nine',
  'ten',
  'eleven',
  'twelve',
  'thirteen',
  'fourteen',
  'fifteen',
  'sixteen',
  'seventeen',
  'eighteen',
  'nineteen',
];
const _tens = [
  '',
  '',
  'twenty',
  'thirty',
  'forty',
  'fifty',
  'sixty',
  'seventy',
  'eighty',
  'ninety',
];

String _belowHundred(int n) {
  if (n < 20) return _ones[n];
  final t = _tens[n ~/ 10];
  return n % 10 == 0 ? t : '$t-${_ones[n % 10]}';
}

String _belowThousand(int n) {
  final h = n ~/ 100;
  final rest = n % 100;
  final parts = [
    if (h > 0) '${_ones[h]} hundred',
    if (rest > 0) _belowHundred(rest),
  ];
  return parts.join(' ');
}

/// 1,23,45,678 → crore / lakh / thousand / hundreds. Crores above 99 repeat the scale.
String _indian(int n) {
  if (n == 0) return 'zero';
  final parts = <String>[];
  final crore = n ~/ 10000000;
  n %= 10000000;
  final lakh = n ~/ 100000;
  n %= 100000;
  final thousand = n ~/ 1000;
  n %= 1000;
  if (crore > 0) {
    parts.add('${crore >= 100 ? _indian(crore) : _belowHundred(crore)} crore');
  }
  if (lakh > 0) parts.add('${_belowHundred(lakh)} lakh');
  if (thousand > 0) parts.add('${_belowHundred(thousand)} thousand');
  if (n > 0) parts.add(_belowThousand(n));
  return parts.join(' ');
}
