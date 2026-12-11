import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../../../core/theme/app_theme.dart';
import 'report_tables.dart';

/// A one-sheet Excel (.xlsx) file of a report, written by hand: an .xlsx is a
/// zip of a few XML files. (The `excel` package cannot be used next to `pdf`:
/// they need different versions of `xml`.) Money, counts and dates are real
/// numbers in the sheet, so the lender can add them up or filter them.
Uint8List buildReportXlsx(ReportPdfInput input) {
  final tables = reportTables(input);
  final sheet = _Sheet();

  sheet.row([_Cell.text(tables.title, _S.title)], wide: true);
  sheet.row([_Cell.text(input.lenderLine, _S.muted)], wide: true);
  sheet.row([_Cell.text(tables.period, _S.plain)], wide: true);
  sheet.row([
    _Cell.text('Made on ${AppTheme.dateTime(input.generatedAt)}', _S.muted),
  ], wide: true);
  sheet.blank();
  for (final (label, value) in tables.summary) {
    sheet.row([_Cell.text(label, _S.plain), _Cell.of(value, _Look.summary)]);
  }
  if (tables.note != null) {
    sheet.blank();
    sheet.row([_Cell.text(tables.note!, _S.muted)], wide: true);
  }
  for (final section in tables.sections) {
    sheet.blank();
    if (section.heading != null) {
      sheet.row([_Cell.text(section.heading!, _S.bold)], wide: true);
    }
    sheet.row([for (final h in section.headers) _Cell.text(h, _S.header)]);
    if (section.rows.isEmpty) {
      sheet.row([_Cell.text('Nothing in this time.', _S.muted)], wide: true);
    }
    for (final (ri, r) in section.rows.indexed) {
      final look = section.strongRows.contains(ri) ? _Look.total : _Look.normal;
      sheet.row([for (final c in r) _Cell.of(c, look)]);
    }
    if (section.total != null) {
      sheet.row([for (final c in section.total!) _Cell.of(c, _Look.total)]);
    }
  }

  final archive = Archive()
    ..addFile(ArchiveFile.string('[Content_Types].xml', _contentTypes))
    ..addFile(ArchiveFile.string('_rels/.rels', _rootRels))
    ..addFile(
      ArchiveFile.string('xl/workbook.xml', _workbook(sheetName(tables.title))),
    )
    ..addFile(ArchiveFile.string('xl/_rels/workbook.xml.rels', _workbookRels))
    ..addFile(ArchiveFile.string('xl/styles.xml', _styles))
    ..addFile(ArchiveFile.string('xl/worksheets/sheet1.xml', sheet.xml()));
  return ZipEncoder().encodeBytes(archive);
}

/// Excel sheet names: at most 31 characters, none of : \ / ? * [ ].
String sheetName(String title) {
  final clean = title.replaceAll(RegExp(r'[:\\/?*\[\]]'), ' ').trim();
  return clean.length <= 31 ? clean : clean.substring(0, 31).trim();
}

/// Days since 30 Dec 1899: how Excel stores a date.
int excelDate(DateTime d) => DateTime.utc(
  d.year,
  d.month,
  d.day,
).difference(DateTime.utc(1899, 12, 30)).inDays;

/// "A", "B", … "Z", "AA", …
String columnName(int index) {
  var n = index + 1;
  var name = '';
  while (n > 0) {
    final r = (n - 1) % 26;
    name = String.fromCharCode(65 + r) + name;
    n = (n - 1) ~/ 26;
  }
  return name;
}

String xmlText(String s) => s
    .replaceAll(RegExp('[\u0000-\u0008\u000B\u000C\u000E-\u001F]'), '')
    .replaceAll('&', '&amp;')
    .replaceAll('<', '&lt;')
    .replaceAll('>', '&gt;')
    .replaceAll('"', '&quot;');

// --- styles (index into cellXfs below) --------------------------------------

abstract final class _S {
  static const plain = 0;
  static const title = 1;
  static const muted = 2;
  static const bold = 3;
  static const header = 4;
  static const money = 5;
  static const date = 6;
  static const percent = 7;
  static const integer = 8;
  static const totalText = 9;
  static const totalMoney = 10;
  static const totalInteger = 11;
  static const boldMoney = 12;
  static const boldInteger = 13;
  static const boldPercent = 14;
  static const totalDate = 15;
  static const totalPercent = 16;
}

enum _Look { normal, total, summary }

class _Cell {
  const _Cell._(this.style, {this.text, this.number});

  _Cell.text(String text, int style) : this._(style, text: text);

  factory _Cell.of(ReportCell c, _Look look) {
    final total = look == _Look.total;
    final summary = look == _Look.summary;
    return switch (c) {
      TextCell(:final text) => _Cell.text(
        text,
        total ? _S.totalText : (summary ? _S.bold : _S.plain),
      ),
      MoneyCell(:final value) => _Cell._(
        total ? _S.totalMoney : (summary ? _S.boldMoney : _S.money),
        number: value,
      ),
      NumberCell(:final value) => _Cell._(
        total ? _S.totalInteger : (summary ? _S.boldInteger : _S.integer),
        number: value,
      ),
      PercentCell(:final value) => _Cell._(
        total ? _S.totalPercent : (summary ? _S.boldPercent : _S.percent),
        number: value,
      ),
      DateCell(:final value) =>
        value == null
            ? _Cell.text('', total ? _S.totalText : _S.plain)
            : _Cell._(total ? _S.totalDate : _S.date, number: excelDate(value)),
    };
  }

  final int style;
  final String? text;
  final num? number;

  /// Characters it takes on screen (for the column width).
  int get width => text != null
      ? text!.length
      : (style == _S.date || style == _S.totalDate ? 11 : 14);

  String xml(String ref) {
    if (number != null) {
      // Money and % to 2 decimals, so a sum like 29499.989999999998 is written 29499.99.
      final n = n2(number!);
      final v = n == n.roundToDouble() ? n.round().toString() : n.toString();
      return '<c r="$ref" s="$style"><v>$v</v></c>';
    }
    if (text!.isEmpty) return '<c r="$ref" s="$style"/>';
    return '<c r="$ref" s="$style" t="inlineStr"><is><t xml:space="preserve">${xmlText(text!)}</t></is></c>';
  }
}

class _Sheet {
  final _rows = <List<_Cell>>[];
  final _widths = <int, int>{};

  /// [wide]: a long single text (title, note) that should not widen column A.
  void row(List<_Cell> cells, {bool wide = false}) {
    _rows.add(cells);
    if (wide) return;
    for (final (i, c) in cells.indexed) {
      if (c.width > (_widths[i] ?? 0)) _widths[i] = c.width;
    }
  }

  void blank() => _rows.add(const []);

  String xml() {
    final b = StringBuffer()
      ..write('<?xml version="1.0" encoding="UTF-8" standalone="yes"?>')
      ..write(
        '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">',
      );
    if (_widths.isNotEmpty) {
      b.write('<cols>');
      final last = _widths.keys.reduce((a, c) => a > c ? a : c);
      for (var i = 0; i <= last; i++) {
        final w = ((_widths[i] ?? 8) + 2).clamp(8, 45);
        b.write(
          '<col min="${i + 1}" max="${i + 1}" width="$w" customWidth="1"/>',
        );
      }
      b.write('</cols>');
    }
    b.write('<sheetData>');
    for (final (r, cells) in _rows.indexed) {
      b.write('<row r="${r + 1}">');
      for (final (c, cell) in cells.indexed) {
        b.write(cell.xml('${columnName(c)}${r + 1}'));
      }
      b.write('</row>');
    }
    b.write('</sheetData></worksheet>');
    return b.toString();
  }
}

// --- package parts ------------------------------------------------------------

const _contentTypes =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">'
    '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
    '<Default Extension="xml" ContentType="application/xml"/>'
    '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
    '<Override PartName="/xl/worksheets/sheet1.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>'
    '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
    '</Types>';

const _rootRels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
    '</Relationships>';

String _workbook(String sheet) =>
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" '
    'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships">'
    '<sheets><sheet name="${xmlText(sheet)}" sheetId="1" r:id="rId1"/></sheets></workbook>';

const _workbookRels =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">'
    '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet1.xml"/>'
    '<Relationship Id="rId2" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>'
    '</Relationships>';

// numFmt 164 = money (Indian grouping is not built into Excel formats; plain 2 decimals),
// 165 = date, 166 = "60.0%" for a value of 60, 1 = whole number (built in).
// Fonts: 0 normal, 1 bold, 2 big bold (title), 3 grey, 4 bold white (header).
// Fills: 0 none, 1 gray125 (both required), 2 navy (header), 3 lavender (totals).
const _styles =
    '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    '<numFmts count="3">'
    '<numFmt numFmtId="164" formatCode="#,##0.00"/>'
    '<numFmt numFmtId="165" formatCode="d mmm yyyy"/>'
    '<numFmt numFmtId="166" formatCode="0.0&quot;%&quot;"/>'
    '</numFmts>'
    '<fonts count="5">'
    '<font><sz val="11"/><name val="Calibri"/></font>'
    '<font><b/><sz val="11"/><name val="Calibri"/></font>'
    '<font><b/><sz val="14"/><color rgb="FF1E1B4B"/><name val="Calibri"/></font>'
    '<font><sz val="10"/><color rgb="FF64748B"/><name val="Calibri"/></font>'
    '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
    '</fonts>'
    '<fills count="4">'
    '<fill><patternFill patternType="none"/></fill>'
    '<fill><patternFill patternType="gray125"/></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FF1E1B4B"/><bgColor indexed="64"/></patternFill></fill>'
    '<fill><patternFill patternType="solid"><fgColor rgb="FFF1F0FF"/><bgColor indexed="64"/></patternFill></fill>'
    '</fills>'
    '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
    '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
    '<cellXfs count="17">'
    '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>' // 0 plain
    '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>' // 1 title
    '<xf numFmtId="0" fontId="3" fillId="0" borderId="0" xfId="0" applyFont="1"/>' // 2 muted
    '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>' // 3 bold
    '<xf numFmtId="0" fontId="4" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>' // 4 header
    '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 5 money
    '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 6 date
    '<xf numFmtId="166" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 7 percent
    '<xf numFmtId="1" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>' // 8 integer
    '<xf numFmtId="0" fontId="1" fillId="3" borderId="0" xfId="0" applyFont="1" applyFill="1"/>' // 9 total text
    '<xf numFmtId="164" fontId="1" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1"/>' // 10
    '<xf numFmtId="1" fontId="1" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1"/>' // 11
    '<xf numFmtId="164" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>' // 12
    '<xf numFmtId="1" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>' // 13
    '<xf numFmtId="166" fontId="1" fillId="0" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1"/>' // 14
    '<xf numFmtId="165" fontId="1" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1"/>' // 15
    '<xf numFmtId="166" fontId="1" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFont="1" applyFill="1"/>' // 16
    '</cellXfs>'
    '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
    '</styleSheet>';

/// Rounded to 2 decimals (paise).
num n2(num v) => v is int ? v : (v * 100).round() / 100;
