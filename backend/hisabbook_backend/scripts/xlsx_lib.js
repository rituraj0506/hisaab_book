/**
 * A small Excel (.xlsx) writer, by hand like the app's own (lib/.../xlsx_writer.dart): an .xlsx
 * is a zip of a few XML files. No package needed (Node's zlib does the zip). Used by
 * backup_to_excel.js (owner, 25 Dec 2026).
 *
 *   buildXlsx([{ name, title: ['line', …], columns: [{ header, type }], rows: [[…]], total }])
 *
 * Column types: 'text', 'money' (₹, Indian grouping, 2 decimals), 'date' ("YYYY-MM-DD" in,
 * shown 25-12-2026), 'int'. Money and dates are real numbers in the sheet, so they can be added
 * up, sorted and filtered. The header row has a filter and stays on screen while scrolling.
 */
const zlib = require('zlib');

const TYPES = new Set(['text', 'money', 'date', 'int']);

/** Excel sheet names: at most 31 characters, none of : \ / ? * [ ]. */
function sheetName(name) {
  const clean = String(name).replace(/[:\\/?*[\]]/g, ' ').trim();
  return clean.length <= 31 ? clean : clean.slice(0, 31).trim();
}

/** "A", "B", … "Z", "AA", … */
function columnName(index) {
  let n = index + 1;
  let name = '';
  while (n > 0) {
    const r = (n - 1) % 26;
    name = String.fromCharCode(65 + r) + name;
    n = Math.floor((n - 1) / 26);
  }
  return name;
}

/** Days since 30 Dec 1899 (how Excel stores a date) of "YYYY-MM-DD". */
function excelDate(ymd) {
  if (!/^\d{4}-\d{2}-\d{2}$/.test(ymd)) throw new Error(`Not a date: ${ymd}`);
  return Math.round((Date.parse(`${ymd}T00:00:00Z`) - Date.UTC(1899, 11, 30)) / 86400000);
}

function xmlText(s) {
  return String(s)
    // eslint-disable-next-line no-control-regex
    .replace(/[\u0000-\u0008\u000B\u000C\u000E-\u001F]/g, '')
    .replace(/&/g, '&amp;')
    .replace(/</g, '&lt;')
    .replace(/>/g, '&gt;')
    .replace(/"/g, '&quot;');
}

/** Rounded to paise, written without float noise (29499.989999 → 29499.99). */
const n2 = (v) => Math.round(v * 100) / 100;

// Styles (index into cellXfs).
const S = { plain: 0, title: 1, muted: 2, header: 3, money: 4, date: 5, int: 6, totalText: 7, totalMoney: 8, totalInt: 9 };
const STYLE_OF = { text: S.plain, money: S.money, date: S.date, int: S.int };
const TOTAL_STYLE_OF = { text: S.totalText, money: S.totalMoney, date: S.totalText, int: S.totalInt };

function cellXml(ref, value, type, style) {
  if (value === null || value === undefined || value === '') return `<c r="${ref}" s="${style}"/>`;
  if (type === 'money' || type === 'int') {
    if (typeof value !== 'number' || !Number.isFinite(value)) throw new Error(`Not a number in ${ref}: ${value}`);
    return `<c r="${ref}" s="${style}"><v>${type === 'int' ? Math.round(value) : n2(value)}</v></c>`;
  }
  if (type === 'date') return `<c r="${ref}" s="${style}"><v>${excelDate(value)}</v></c>`;
  return `<c r="${ref}" s="${style}" t="inlineStr"><is><t xml:space="preserve">${xmlText(value)}</t></is></c>`;
}

function shownWidth(value, type) {
  if (type === 'date') return 10;
  if (type === 'money') return `₹${Math.round(value ?? 0).toLocaleString('en-IN')}.00`.length;
  return String(value ?? '').length;
}

function sheetXml({ title = [], columns, rows, total }) {
  for (const c of columns) if (!TYPES.has(c.type)) throw new Error(`Unknown column type: ${c.type}`);
  const widths = columns.map((c) => c.header.length);
  for (const r of [...rows, ...(total ? [total] : [])]) {
    r.forEach((v, i) => {
      widths[i] = Math.max(widths[i], shownWidth(v, columns[i].type));
    });
  }

  const out = [];
  let r = 0;
  const row = (cells) => {
    r += 1;
    out.push(`<row r="${r}">${cells.map((c, i) => c(`${columnName(i)}${r}`)).join('')}</row>`);
  };
  for (const [i, line] of title.entries()) row([(ref) => cellXml(ref, line, 'text', i === 0 ? S.title : S.muted)]);
  if (title.length) r += 1; // one blank row
  const headerRow = r + 1;
  row(columns.map((c) => (ref) => cellXml(ref, c.header, 'text', S.header)));
  for (const values of rows) row(columns.map((c, i) => (ref) => cellXml(ref, values[i], c.type, STYLE_OF[c.type])));
  const lastDataRow = r;
  if (total) row(columns.map((c, i) => (ref) => cellXml(ref, total[i], c.type, TOTAL_STYLE_OF[c.type])));

  const lastCol = columnName(columns.length - 1);
  const cols = widths.map((w, i) => `<col min="${i + 1}" max="${i + 1}" width="${Math.min(50, Math.max(8, w + 2))}" customWidth="1"/>`).join('');
  return '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
    + '<worksheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
    + `<sheetViews><sheetView workbookViewId="0"><pane ySplit="${headerRow}" topLeftCell="A${headerRow + 1}" activePane="bottomLeft" state="frozen"/></sheetView></sheetViews>`
    + `<cols>${cols}</cols>`
    + `<sheetData>${out.join('')}</sheetData>`
    + `<autoFilter ref="A${headerRow}:${lastCol}${Math.max(headerRow, lastDataRow)}"/>`
    + '</worksheet>';
}

// Money: ₹ with Indian grouping (12,34,567.89). Date: 25-12-2026.
const MONEY = '[&gt;=10000000]&quot;₹&quot;##\\,##\\,##\\,##0.00;[&gt;=100000]&quot;₹&quot;##\\,##\\,##0.00;&quot;₹&quot;#,##0.00';
const STYLES = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>'
  + '<styleSheet xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main">'
  + `<numFmts count="2"><numFmt numFmtId="164" formatCode="${MONEY}"/><numFmt numFmtId="165" formatCode="dd\\-mm\\-yyyy"/></numFmts>`
  + '<fonts count="4">'
  + '<font><sz val="11"/><name val="Calibri"/></font>'
  + '<font><b/><sz val="14"/><color rgb="FF1E1B4B"/><name val="Calibri"/></font>'
  + '<font><sz val="10"/><color rgb="FF64748B"/><name val="Calibri"/></font>'
  + '<font><b/><sz val="11"/><color rgb="FFFFFFFF"/><name val="Calibri"/></font>'
  + '</fonts>'
  + '<fills count="4">'
  + '<fill><patternFill patternType="none"/></fill>'
  + '<fill><patternFill patternType="gray125"/></fill>'
  + '<fill><patternFill patternType="solid"><fgColor rgb="FF1E1B4B"/><bgColor indexed="64"/></patternFill></fill>'
  + '<fill><patternFill patternType="solid"><fgColor rgb="FFF1F0FF"/><bgColor indexed="64"/></patternFill></fill>'
  + '</fills>'
  + '<borders count="1"><border><left/><right/><top/><bottom/><diagonal/></border></borders>'
  + '<cellStyleXfs count="1"><xf numFmtId="0" fontId="0" fillId="0" borderId="0"/></cellStyleXfs>'
  + '<cellXfs count="10">'
  + '<xf numFmtId="0" fontId="0" fillId="0" borderId="0" xfId="0"/>'
  + '<xf numFmtId="0" fontId="1" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
  + '<xf numFmtId="0" fontId="2" fillId="0" borderId="0" xfId="0" applyFont="1"/>'
  + '<xf numFmtId="0" fontId="3" fillId="2" borderId="0" xfId="0" applyFont="1" applyFill="1"/>'
  + '<xf numFmtId="164" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
  + '<xf numFmtId="165" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
  + '<xf numFmtId="1" fontId="0" fillId="0" borderId="0" xfId="0" applyNumberFormat="1"/>'
  + '<xf numFmtId="0" fontId="0" fillId="3" borderId="0" xfId="0" applyFill="1"/>'
  + '<xf numFmtId="164" fontId="0" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFill="1"/>'
  + '<xf numFmtId="1" fontId="0" fillId="3" borderId="0" xfId="0" applyNumberFormat="1" applyFill="1"/>'
  + '</cellXfs>'
  + '<cellStyles count="1"><cellStyle name="Normal" xfId="0" builtinId="0"/></cellStyles>'
  + '</styleSheet>';

function packageParts(sheets) {
  const names = sheets.map((s) => sheetName(s.name));
  if (new Set(names.map((n) => n.toLowerCase())).size !== names.length) throw new Error('Two sheets with the same name');
  const xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
  return [
    ['[Content_Types].xml', `${xml}<Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">`
      + '<Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>'
      + '<Default Extension="xml" ContentType="application/xml"/>'
      + '<Override PartName="/xl/workbook.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.sheet.main+xml"/>'
      + names.map((_, i) => `<Override PartName="/xl/worksheets/sheet${i + 1}.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.worksheet+xml"/>`).join('')
      + '<Override PartName="/xl/styles.xml" ContentType="application/vnd.openxmlformats-officedocument.spreadsheetml.styles+xml"/>'
      + '</Types>'],
    ['_rels/.rels', `${xml}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
      + '<Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="xl/workbook.xml"/>'
      + '</Relationships>'],
    ['xl/workbook.xml', `${xml}<workbook xmlns="http://schemas.openxmlformats.org/spreadsheetml/2006/main" `
      + 'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"><sheets>'
      + names.map((n, i) => `<sheet name="${xmlText(n)}" sheetId="${i + 1}" r:id="rId${i + 1}"/>`).join('')
      + '</sheets>'
      + `<definedNames>${sheets.map((s, i) => {
        const header = (s.title?.length ? s.title.length + 1 : 0) + 1;
        const last = header + s.rows.length;
        return `<definedName name="_xlnm._FilterDatabase" localSheetId="${i}" hidden="1">'${xmlText(names[i]).replace(/'/g, "''")}'!$A$${header}:$${columnName(s.columns.length - 1)}$${Math.max(header, last)}</definedName>`;
      }).join('')}</definedNames>`
      + '</workbook>'],
    ['xl/_rels/workbook.xml.rels', `${xml}<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">`
      + names.map((_, i) => `<Relationship Id="rId${i + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/worksheet" Target="worksheets/sheet${i + 1}.xml"/>`).join('')
      + `<Relationship Id="rId${names.length + 1}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/styles" Target="styles.xml"/>`
      + '</Relationships>'],
    ['xl/styles.xml', STYLES],
    ...sheets.map((s, i) => [`xl/worksheets/sheet${i + 1}.xml`, sheetXml(s)]),
  ];
}

/** A zip (deflate) of [name, text] files. */
function zip(files) {
  const locals = [];
  const centrals = [];
  let offset = 0;
  for (const [name, text] of files) {
    const data = Buffer.from(text, 'utf8');
    const packed = zlib.deflateRawSync(data);
    const nameBuf = Buffer.from(name, 'utf8');
    const crc = zlib.crc32(data);
    const local = Buffer.alloc(30);
    local.writeUInt32LE(0x04034b50, 0);
    local.writeUInt16LE(20, 4); // version needed
    local.writeUInt16LE(0x0800, 6); // UTF-8 names
    local.writeUInt16LE(8, 8); // deflate
    local.writeUInt32LE(0x00210000, 10); // time 00:00, date 1 Jan 1980
    local.writeUInt32LE(crc, 14);
    local.writeUInt32LE(packed.length, 18);
    local.writeUInt32LE(data.length, 22);
    local.writeUInt16LE(nameBuf.length, 26);
    locals.push(local, nameBuf, packed);

    const central = Buffer.alloc(46);
    central.writeUInt32LE(0x02014b50, 0);
    central.writeUInt16LE(20, 4);
    central.writeUInt16LE(20, 6);
    central.writeUInt16LE(0x0800, 8);
    central.writeUInt16LE(8, 10);
    central.writeUInt32LE(0x00210000, 12);
    central.writeUInt32LE(crc, 16);
    central.writeUInt32LE(packed.length, 20);
    central.writeUInt32LE(data.length, 24);
    central.writeUInt16LE(nameBuf.length, 28);
    central.writeUInt32LE(offset, 42);
    centrals.push(central, nameBuf);
    offset += 30 + nameBuf.length + packed.length;
  }
  const centralSize = centrals.reduce((t, b) => t + b.length, 0);
  const end = Buffer.alloc(22);
  end.writeUInt32LE(0x06054b50, 0);
  end.writeUInt16LE(files.length, 8);
  end.writeUInt16LE(files.length, 10);
  end.writeUInt32LE(centralSize, 12);
  end.writeUInt32LE(offset, 16);
  return Buffer.concat([...locals, ...centrals, end]);
}

/** The .xlsx file (a Buffer) of the given sheets. */
function buildXlsx(sheets) {
  if (!sheets.length) throw new Error('No sheets');
  return zip(packageParts(sheets));
}

module.exports = { buildXlsx, sheetName, columnName, excelDate, xmlText };
