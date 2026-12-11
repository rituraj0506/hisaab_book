// Owner, 11 Dec 2026: the app must say "EMI" (one-time loans: "Payment"),
// never "kisht" / "kishte". This guard scans every string literal in lib/
// (screens, PDFs, reports, messages) so the old word cannot come back.
//
// Code names (kishtNo, KishtStatus, ...) and API values ('kisht' purpose,
// JSON keys like 'kishteLeft') are NOT user text and are allowed.
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// String literals in [src] with comments removed. Simple scanner: good enough
/// for our code (single / double quotes, triple quotes, raw strings).
List<String> stringLiterals(String src) {
  final out = <String>[];
  var i = 0;
  while (i < src.length) {
    final c = src[i];
    // Comments.
    if (c == '/' && i + 1 < src.length && src[i + 1] == '/') {
      final end = src.indexOf('\n', i);
      i = end < 0 ? src.length : end;
      continue;
    }
    if (c == '/' && i + 1 < src.length && src[i + 1] == '*') {
      final end = src.indexOf('*/', i + 2);
      i = end < 0 ? src.length : end + 2;
      continue;
    }
    if (c == "'" || c == '"') {
      final triple = src.startsWith(c * 3, i);
      final quote = triple ? c * 3 : c;
      var j = i + quote.length;
      while (j < src.length && !src.startsWith(quote, j)) {
        if (src[j] == r'\') j++;
        if (!triple && src[j] == '\n') break;
        j++;
      }
      out.add(src.substring(i + quote.length, j.clamp(0, src.length)));
      i = j + quote.length;
      continue;
    }
    i++;
  }
  return out;
}

/// Literals that are code, not words a person reads: API values / JSON keys.
final _codeOnly = RegExp(r'^[a-zA-Z_]+$');
final _word = RegExp(r'\bkisht(e)?\b', caseSensitive: false);

/// Drops interpolated code (`${kishte.length}`, `$kishte`): variable names, not words.
String withoutCode(String lit) =>
    lit.replaceAll(RegExp(r'\$\{[^}]*\}'), '').replaceAll(RegExp(r'\$[a-zA-Z_]\w*'), '');

void main() {
  test('scanner finds words in literals and skips comments', () {
    final lits = stringLiterals("// kisht here\nfinal a = 'Pay kisht'; /* kisht */ final b = \"x\";");
    expect(lits, ['Pay kisht', 'x']);
    expect(_word.hasMatch(withoutCode(r'Show all ${kishte.length} EMIs')), isFalse);
    expect(_word.hasMatch(withoutCode(r'Next kisht $n')), isTrue);
  });

  test('no "kisht" / "kishte" word in any user-visible text in lib/', () {
    final bad = <String>[];
    final files = Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) => f.path.endsWith('.dart'));
    for (final f in files) {
      for (final lit in stringLiterals(f.readAsStringSync())) {
        if (_codeOnly.hasMatch(lit)) continue; // 'kisht', 'kishteLeft' ...
        if (_word.hasMatch(withoutCode(lit))) bad.add('${f.path}: "$lit"');
      }
    }
    expect(bad, isEmpty, reason: 'Use "EMI" / emiWord() instead:\n${bad.join('\n')}');
  });
}
