/**
 * Backup → Excel (owner, 25 Dec 2026): a readable file of every loan, payment and amount left,
 * with the app's own numbers. In-memory MongoDB only: never the live one.
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const zlib = require('zlib');
const { execFile } = require('child_process');
const mongoose = require('mongoose');
const { buildXlsx, sheetName, columnName, excelDate } = require('../scripts/xlsx_lib');
const { buildWorkbook } = require('../scripts/backup_excel_lib');
const { backup } = require('../scripts/backup_lib');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

const TODAY = todayInIndia();
const GIVEN = addDays(TODAY, -70); // EMIs 1 and 2 late
const auth = (o) => ({ Authorization: o.auth });

// --- reading an .xlsx back (zip + sheet XML), for the checks ---------------------------------

function unzip(buf) {
  const files = {};
  let end = buf.length - 22;
  while (buf.readUInt32LE(end) !== 0x06054b50) end -= 1;
  const count = buf.readUInt16LE(end + 10);
  let p = buf.readUInt32LE(end + 16);
  for (let i = 0; i < count; i += 1) {
    expect(buf.readUInt32LE(p)).toBe(0x02014b50);
    const method = buf.readUInt16LE(p + 10);
    const crc = buf.readUInt32LE(p + 16);
    const packedSize = buf.readUInt32LE(p + 20);
    const nameLen = buf.readUInt16LE(p + 28);
    const local = buf.readUInt32LE(p + 42);
    const name = buf.toString('utf8', p + 46, p + 46 + nameLen);
    const start = local + 30 + buf.readUInt16LE(local + 26) + buf.readUInt16LE(local + 28);
    const packed = buf.subarray(start, start + packedSize);
    const data = method === 8 ? zlib.inflateRawSync(packed) : packed;
    expect(zlib.crc32(data)).toBe(crc);
    files[name] = data.toString('utf8');
    p += 46 + nameLen + buf.readUInt16LE(p + 30) + buf.readUInt16LE(p + 32);
  }
  return files;
}

const unescape = (s) => s.replace(/&lt;/g, '<').replace(/&gt;/g, '>').replace(/&quot;/g, '"').replace(/&amp;/g, '&');

/** { sheetName: [[cell values]] } — numbers as numbers, text as text. */
function readXlsx(buf) {
  const files = unzip(buf);
  const names = [...files['xl/workbook.xml'].matchAll(/<sheet name="([^"]*)"/g)].map((m) => unescape(m[1]));
  const out = {};
  names.forEach((name, i) => {
    const rows = [];
    for (const row of files[`xl/worksheets/sheet${i + 1}.xml`].matchAll(/<row r="(\d+)">(.*?)<\/row>/g)) {
      rows[Number(row[1]) - 1] = [...row[2].matchAll(/<c r="([A-Z]+)\d+" s="\d+"(?: t="inlineStr")?(?:\/>|>(.*?)<\/c>)/g)].map((c) => {
        if (c[2] === undefined) return null;
        const t = c[2].match(/<t xml:space="preserve">(.*)<\/t>/);
        return t ? unescape(t[1]) : Number(c[2].replace(/<\/?v>/g, ''));
      });
    }
    out[name] = Array.from(rows, (r) => r ?? []);
  });
  return { out, files };
}

/** Rows of a data sheet as objects by header. */
function table(sheet) {
  const h = sheet.findIndex((r) => r[0] === 'Account' || r[0] === 'What');
  if (h < 0) throw new Error('No header row');
  const headers = sheet[h];
  return sheet.slice(h + 1).map((r) => Object.fromEntries(headers.map((x, i) => [x, r[i] ?? null])));
}

// --- the writer --------------------------------------------------------------------------------

describe('xlsx writer', () => {
  test('a valid zip: every part inflates with the right CRC; one sheet file per sheet', () => {
    const buf = buildXlsx([
      { name: 'One', columns: [{ header: 'A', type: 'text' }], rows: [['x']] },
      { name: 'Two', columns: [{ header: 'B', type: 'int' }], rows: [[1]] },
    ]);
    const files = unzip(buf);
    expect(Object.keys(files).sort()).toEqual([
      '[Content_Types].xml', '_rels/.rels', 'xl/_rels/workbook.xml.rels', 'xl/styles.xml',
      'xl/workbook.xml', 'xl/worksheets/sheet1.xml', 'xl/worksheets/sheet2.xml',
    ]);
    expect(files['[Content_Types].xml']).toContain('/xl/worksheets/sheet2.xml');
  });

  test('money to 2 decimals, dates as Excel days, text escaped, empty cells blank', () => {
    const { out } = readXlsx(buildXlsx([{
      name: 'S',
      title: ['Title & <more>'],
      columns: [{ header: 'Name', type: 'text' }, { header: 'Amt', type: 'money' }, { header: 'On', type: 'date' }, { header: 'N', type: 'int' }],
      rows: [['Ram & "Shyam" <x>', 29499.989999999998, '2026-12-25', 3], ['', null, null, null]],
      total: ['Total', 29499.99, null, 3],
    }]));
    expect(out.S[0]).toEqual(['Title & <more>']);
    expect(out.S[1]).toEqual([]); // a blank row under the title
    expect(out.S[2]).toEqual(['Name', 'Amt', 'On', 'N']);
    expect(out.S[3]).toEqual(['Ram & "Shyam" <x>', 29499.99, 46381, 3]);
    expect(out.S[4]).toEqual([null, null, null, null]);
    expect(out.S[5]).toEqual(['Total', 29499.99, null, 3]);
  });

  test('helpers: Excel dates, column names, sheet names', () => {
    expect(excelDate('2026-01-01')).toBe(46023);
    expect(excelDate('1900-03-01')).toBe(61);
    expect(() => excelDate('25-12-2026')).toThrow();
    expect([0, 25, 26, 27, 701, 702].map(columnName)).toEqual(['A', 'Z', 'AA', 'AB', 'ZZ', 'AAA']);
    expect(sheetName('a/b:c?d*e[f]g\\h')).toBe('a b c d e f g h');
    expect(sheetName('x'.repeat(40))).toHaveLength(31);
  });

  test('refuses what Excel would not open: two sheets of one name, a bad number, an unknown type', () => {
    const sheet = (name, rows = [[1]], type = 'int') => ({ name, columns: [{ header: 'A', type }], rows });
    expect(() => buildXlsx([sheet('Loans'), sheet('loans')])).toThrow(/same name/);
    expect(() => buildXlsx([sheet('A', [['12']])])).toThrow(/Not a number/);
    expect(() => buildXlsx([sheet('A', [[1]], 'float')])).toThrow(/Unknown column type/);
    expect(() => buildXlsx([])).toThrow(/No sheets/);
  });

  test('money shows ₹ with Indian grouping and dates as dd-mm-yyyy; header has a filter and stays on screen', () => {
    const files = unzip(buildXlsx([{ name: 'S', columns: [{ header: 'A', type: 'money' }], rows: [[1]] }]));
    expect(files['xl/styles.xml']).toContain('##\\,##\\,##0.00');
    expect(files['xl/styles.xml']).toContain('₹');
    expect(files['xl/styles.xml']).toContain('dd\\-mm\\-yyyy');
    expect(files['xl/worksheets/sheet1.xml']).toContain('<autoFilter ref="A1:A2"/>');
    expect(files['xl/worksheets/sheet1.xml']).toContain('state="frozen"');
  });
});

// --- the sheets, against the app's own numbers -------------------------------------------------

describe('records from a backup', () => {
  beforeAll(startDb);
  afterAll(stopDb);
  beforeEach(clearDb);

  const create = async (owner, body) => {
    const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
    if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
    return res.body.data.loan;
  };
  const pay = async (owner, id, body) => {
    const res = await api().post(`/api/v1/loans/${id}/payments`).set(auth(owner)).send({ mode: 'cash', ...body });
    if (res.status !== 201) throw new Error(`pay ${res.status} ${JSON.stringify(res.body)}`);
    return res.body.data.payment;
  };
  const emi = (borrowerId, extra = {}) => ({
    kind: 'emi', borrowerId, principal: 100000, givenOn: GIVEN,
    interest: { mode: 'rate', ratePercent: 18, ratePer: 'loan' }, emi: { count: 12, frequency: 'monthly' },
    penalty: { amount: 200, graceDays: 0 }, ...extra,
  });

  /** Late EMI loan with a payment, a closed loan, a cancelled one, a byaj loan, an undone payment, a removed borrower. */
  async function someData() {
    const owner = await registerOwner({ name: 'Ak Enterprises' });
    const sandeep = await createBorrower(owner, { name: 'Sandeep & Sons', address: { line: 'House 4', city: 'Rampur', district: 'Bareilly', pincode: '243001' } });
    const ravi = await createBorrower(owner, { name: 'Ravi' });
    const gone = await createBorrower(owner, { name: 'Mohan' });

    const late = await create(owner, emi(sandeep.id, { assignedTo: 'Sharma Motors', purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP 25 AB 1234' } }));
    await pay(owner, late.id, { amount: 5000 });
    const undone = await pay(owner, late.id, { amount: 700 });
    const u = await api().post(`/api/v1/loans/${late.id}/payments/${undone.id}/undo`).set(auth(owner)).send({ reason: 'Entered twice' });
    if (u.status !== 200) throw new Error(`undo ${u.status} ${JSON.stringify(u.body)}`);

    const closed = await create(owner, { kind: 'one_time', borrowerId: ravi.id, principal: 20000, givenOn: GIVEN, interest: { mode: 'amount', amount: 2000 }, dueOn: addDays(GIVEN, 30) });
    await pay(owner, closed.id, { amount: 22000 });

    const cancelled = await create(owner, emi(ravi.id, { principal: 5000 }));
    const c = await api().post(`/api/v1/loans/${cancelled.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong amount' });
    if (c.status !== 200) throw new Error(`cancel ${c.status} ${JSON.stringify(c.body)}`);

    const byaj = await create(owner, { kind: 'byaj', borrowerId: gone.id, principal: 50000, givenOn: GIVEN, interest: { ratePercent: 2, ratePer: 'month', method: 'reducing' } });
    await pay(owner, byaj.id, { amount: 1000 });

    const other = await registerOwner({ name: 'Second Lender' });
    const o = await createBorrower(other, { name: 'Other Person' });
    await create(other, emi(o.id, { principal: 30000 }));

    const empty = await registerOwner({ name: 'Empty Test' }); // nothing in it

    return { owner, other, empty, sandeep, ravi, gone, late, closed, cancelled, byaj };
  }

  const statement = async (owner, borrowerId) =>
    (await api().get(`/api/v1/borrowers/${borrowerId}/statement`).set(auth(owner))).body.data.statement;

  test('every loan row has the numbers of the app\'s statement, to the paisa', async () => {
    const d = await someData();
    const sheets = await buildWorkbook({ ownerId: d.owner.user.id, asOf: TODAY, madeAt: 'now', backupName: 'test' });
    const loans = sheets.find((s) => s.name === 'Loans');
    const col = (h) => loans.columns.findIndex((c) => c.header === h);
    const rowOf = (no) => loans.rows.find((r) => r[col('Loan no.')] === no);

    let checked = 0;
    for (const b of [d.sandeep, d.ravi, d.gone]) {
      for (const part of (await statement(d.owner, b.id)).loans) {
        const r = rowOf(part.loan.loanNumber);
        expect({
          principal: r[col('Loan amount')], received: r[col('Received')], left: r[col('Total left')],
          principalLeft: r[col('Principal left')], interestLeft: r[col('Interest left')], penaltyLeft: r[col('Penalty left')],
          lateCount: r[col('Late EMIs')], late: r[col('Late amount')], days: r[col('Days late')],
        }).toEqual({
          principal: part.loan.principal, received: part.received.amount, left: part.loan.totalOutstanding,
          principalLeft: part.loan.principalOutstanding, interestLeft: part.loan.interestSummary.left, penaltyLeft: part.loan.penaltyLeft,
          lateCount: part.loan.overdueCount, late: part.loan.overdueAmount, days: part.loan.daysOverdue,
        });
        checked += 1;
      }
    }
    expect(checked).toBe(3); // the cancelled loan is never in a borrower statement

    const lateRow = rowOf(d.late.loanNumber);
    expect(lateRow[col('Late EMIs')]).toBe(2);
    expect(lateRow[col('Penalty left')]).toBeGreaterThan(0);
    expect(lateRow[col('Assigned to')]).toBe('Sharma Motors');
    expect(lateRow[col('Vehicle no.')]).toBe('UP 25 AB 1234');
    expect(lateRow[col('For')]).toBe('E-rickshaw');
    expect(rowOf(d.closed.loanNumber)[col('Status')]).toBe('Closed');
    expect(rowOf(d.closed.loanNumber)[col('Total left')]).toBe(0);
    expect(rowOf(d.cancelled.loanNumber)[col('Status')]).toBe('Cancelled (Wrong amount)');
    expect(rowOf(d.cancelled.loanNumber)[col('Total left')]).toBe(0);
    expect(rowOf(d.byaj.loanNumber)[col('Type')]).toBe('Monthly interest (byaj)');
    expect(loans.rows).toHaveLength(4); // this account's only
  });

  test('borrower totals equal the borrower statement; a removed borrower is still listed', async () => {
    const d = await someData();
    const del = await api().delete(`/api/v1/borrowers/${d.gone.id}`).set(auth(d.owner));
    const sheets = await buildWorkbook({ ownerId: d.owner.user.id, asOf: TODAY, madeAt: 'now', backupName: 'test' });
    const rows = table([[...sheets[1].columns.map((c) => c.header)], ...sheets[1].rows]);
    for (const b of [d.sandeep, d.ravi, d.gone]) {
      const t = (await statement(d.owner, b.id)).totals;
      const r = rows.find((x) => x.Name === b.name);
      expect({ loans: r.Loans, amount: r['Loan amount'], received: r.Received, left: r['Total left'], late: r['Late amount'] })
        .toEqual({ loans: t.loans, amount: t.loanAmount, received: t.received, left: t.totalLeft, late: t.lateAmount });
    }
    expect(rows.find((x) => x.Name === 'Sandeep & Sons').Address).toBe('House 4, Rampur, Bareilly, 243001');
    if (del.status === 200) expect(rows.find((x) => x.Name === 'Mohan')['Removed from app']).toBe('Yes');
  });

  test('payments: one row each with the split; an undone one is marked and left out of the total', async () => {
    const d = await someData();
    const sheets = await buildWorkbook({ ownerId: d.owner.user.id, asOf: TODAY, madeAt: 'now', backupName: 'test' });
    const p = sheets.find((s) => s.name === 'Payments');
    const rows = table([p.columns.map((c) => c.header), ...p.rows]);
    expect(rows).toHaveLength(4);
    const undone = rows.find((r) => r.Undone);
    expect(undone).toMatchObject({ Amount: 700, Undone: 'Yes (Entered twice)' });
    const kept = rows.filter((r) => !r.Undone);
    expect(p.total[6]).toBe(5000 + 22000 + 1000);
    for (const r of kept) {
      const split = Math.round((r['To interest'] + r['To principal'] + r['To penalty'] + r['To charges']) * 100) / 100;
      expect(split).toBe(r.Amount);
      expect(r['Receipt no.']).toBeTruthy();
      expect(r.Mode).toBe('Cash');
    }
    // received on the Loans sheet = payments not undone
    const loans = sheets.find((s) => s.name === 'Loans');
    expect(loans.total[12]).toBe(p.total[6]);
    expect(d.late).toBeTruthy();
  });

  test('"left" and "late" are as of the backup\'s day, not the day the Excel is made', async () => {
    const d = await someData();
    const lateOn = async (asOf) => {
      const loans = (await buildWorkbook({ ownerId: d.owner.user.id, asOf, madeAt: 'x', backupName: 'x' })).find((s) => s.name === 'Loans');
      const col = (h) => loans.columns.findIndex((c) => c.header === h);
      return loans.rows.find((r) => r[col('Loan no.')] === d.late.loanNumber)[col('Late EMIs')];
    };
    expect(await lateOn(TODAY)).toBe(2);
    expect(await lateOn(addDays(GIVEN, 45))).toBe(1);
  });

  test('one workbook per account: another account\'s borrowers, loans and payments never get in', async () => {
    const d = await someData();
    const text = (sheets) => JSON.stringify(sheets);
    const mine = await buildWorkbook({ ownerId: d.owner.user.id, asOf: TODAY, madeAt: 'x', backupName: 'x' });
    const theirs = await buildWorkbook({ ownerId: d.other.user.id, asOf: TODAY, madeAt: 'x', backupName: 'x' });
    expect(text(mine)).not.toContain('Other Person');
    expect(text(mine)).not.toContain('Second Lender');
    expect(text(theirs)).not.toContain('Sandeep');
    expect(text(theirs)).not.toContain('Ak Enterprises');
    expect(theirs.find((s) => s.name === 'Loans').rows).toHaveLength(1);
    expect(theirs.find((s) => s.name === 'Payments').rows).toHaveLength(0);
    expect(theirs.find((s) => s.name === 'Borrowers').rows).toHaveLength(1);
    expect(mine[0].title[1]).toBe(`Account: Ak Enterprises · ${d.owner.user.mobile}`);
    await expect(buildWorkbook({ asOf: TODAY, madeAt: 'x', backupName: 'x' })).rejects.toThrow(/ownerId is required/);
  });

  test('npm run backup-to-excel: from a backup file to an .xlsx; no password, session or Aadhaar in it', async () => {
    const d = await someData();
    const dir = fs.mkdtempSync(path.join(os.tmpdir(), 'akf-excel-'));
    try {
      const { file } = await backup(mongoose.connection.db, dir, { now: new Date() });
      const stdout = await new Promise((resolve, reject) => {
        execFile(process.execPath, [path.join(__dirname, '../scripts/backup_to_excel.js'), file, '--out', dir], { timeout: 120000 }, (err, out, errOut) => (err ? reject(new Error(`${err.message}\n${errOut}`)) : resolve(out)));
      });
      const made = fs.readdirSync(dir).filter((f) => f.endsWith('.xlsx')).sort();
      // One file per account with data, named by its mobile; the empty account gets none.
      expect(made).toEqual([d.owner.user.mobile, d.other.user.mobile].sort().map((m) => expect.stringMatching(new RegExp(`^akfinance_records_\\d{4}-\\d{2}-\\d{2}_\\d{4}_${m}\\.xlsx$`))));
      expect(made.join()).not.toContain(d.empty.user.mobile);
      expect(stdout).toContain('one file per account');
      const xlsx = made.find((f) => f.includes(d.owner.user.mobile));
      const buf = fs.readFileSync(path.join(dir, xlsx));
      const { out, files } = readXlsx(buf);
      expect(Object.keys(out)).toEqual(['Summary', 'Borrowers', 'Loans', 'Payments', 'EMI schedule']);

      // The same numbers as the statement, after backup → restore → Excel.
      const loans = table(out.Loans);
      for (const part of (await statement(d.owner, d.sandeep.id)).loans) {
        const r = loans.find((x) => x['Loan no.'] === part.loan.loanNumber && x.Borrower === 'Sandeep & Sons');
        expect([r['Total left'], r.Received]).toEqual([part.loan.totalOutstanding, part.received.amount]);
      }
      const emiRows = table(out['EMI schedule']).filter((r) => r['Loan no.'] === d.late.loanNumber && r.Account.startsWith('Ak Enterprises'));
      expect(emiRows).toHaveLength(12);
      expect(emiRows.filter((r) => r.Status === 'Late')).toHaveLength(2);

      const all = Object.values(files).join('');
      const users = await mongoose.connection.db.collection('users').find({}).toArray();
      for (const u of users) expect(all).not.toContain(u.passwordHash);
      expect(all).not.toContain('$2b$');
      expect(all).not.toContain(d.owner.refreshToken);
      expect(all).not.toMatch(/passwordHash|refreshSessions|aadhaar|ownerId/i);
    } finally {
      fs.rmSync(dir, { recursive: true, force: true });
    }
  }, 240000);
});
