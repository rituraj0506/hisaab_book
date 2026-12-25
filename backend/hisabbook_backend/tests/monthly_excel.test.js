/**
 * The month's Excel, made by the daily backup (owner, 25 Dec 2026). In-memory MongoDB only.
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const mongoose = require('mongoose');
const { monthsDue, makeMonthlyExcel, isLastDayOfMonth } = require('../scripts/monthly_excel');
const { backup, fileNameFor } = require('../scripts/backup_lib');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');

/** A backup name for an India date and time, e.g. b('2026-11-30', '23:30'). */
const b = (ymd, hm = '23:30') => fileNameFor(new Date(`${ymd}T${hm}:00+05:30`));
const x = (ymd, hm, mobile = '8791631418') => `akfinance_records_${ymd}_${hm.replace(':', '')}_${mobile}.xlsx`;

describe('which month is due', () => {
  test('last day of a month', () => {
    expect(['2026-12-31', '2026-11-30', '2027-02-28', '2028-02-29', '2028-02-28', '2026-12-30'].map(isLastDayOfMonth))
      .toEqual([true, true, true, true, false, false]);
  });

  test('the last day, after that night\'s backup: this month\'s Excel from that backup', () => {
    const backups = [b('2026-12-29'), b('2026-12-30'), b('2026-12-31')];
    expect(monthsDue(backups, [], '2026-12-31')).toEqual([b('2026-12-31')]);
  });

  test('any other day of the month: nothing', () => {
    expect(monthsDue([b('2026-12-24'), b('2026-12-25')], [], '2026-12-25')).toEqual([]);
    // the last day, but its backup is not made yet (only yesterday's): wait for it
    expect(monthsDue([b('2026-12-30')], [], '2026-12-31')).toEqual([]);
  });

  test('laptop off on the last day: the next backup makes last month\'s from its last backup', () => {
    const backups = [b('2026-12-28'), b('2026-12-29', '09:10'), b('2027-01-03')];
    expect(monthsDue(backups, [], '2027-01-03')).toEqual([b('2026-12-29', '09:10')]);
  });

  test('a month that already has its Excel is never made again', () => {
    const backups = [b('2026-12-31'), b('2027-01-01')];
    expect(monthsDue(backups, [x('2026-12-31', '23:30')], '2027-01-01')).toEqual([]);
    // an Excel made by hand mid-month also counts as that month's
    expect(monthsDue(backups, [x('2026-12-15', '14:07', '9988776615')], '2027-01-01')).toEqual([]);
  });

  test('several missed months: each one, oldest first; other files are ignored', () => {
    const backups = [b('2026-12-20'), b('2027-01-31', '08:00'), b('2027-02-10'), b('2027-03-02'), 'backup.log', 'notes.txt'];
    expect(monthsDue(backups, ['desktop.ini'], '2027-03-02')).toEqual([b('2026-12-20'), b('2027-01-31', '08:00'), b('2027-02-10')]);
  });
});

describe('made by the backup', () => {
  beforeAll(startDb);
  afterAll(stopDb);
  beforeEach(clearDb);

  let dir;
  let excelDir;
  beforeEach(() => {
    dir = fs.mkdtempSync(path.join(os.tmpdir(), 'akf-monthly-'));
    excelDir = path.join(dir, 'excel');
  });
  afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

  test('writes the month\'s Excel once, one file per account, from the month\'s last backup', async () => {
    const owner = await registerOwner();
    const borrower = await createBorrower(owner, { name: 'Ram' });
    const res = await api().post('/api/v1/loans').set('Authorization', owner.auth).send({
      kind: 'emi', borrowerId: borrower.id, principal: 10000, givenOn: '2026-11-01',
      interest: { mode: 'rate', ratePercent: 12, ratePer: 'loan' }, emi: { count: 10, frequency: 'monthly' },
    });
    expect(res.status).toBe(201);
    const db = mongoose.connection.db;
    await backup(db, dir, { now: new Date('2026-11-29T23:30:00+05:30') });
    await backup(db, dir, { now: new Date('2026-11-30T23:30:00+05:30') });
    await backup(db, dir, { now: new Date('2026-12-01T23:30:00+05:30') });

    const made = await makeMonthlyExcel(dir, excelDir, '2026-12-01');
    expect(made.map((f) => path.basename(f))).toEqual([x('2026-11-30', '23:30', owner.user.mobile)]);
    expect(fs.statSync(made[0]).size).toBeGreaterThan(1000);

    expect(await makeMonthlyExcel(dir, excelDir, '2026-12-02')).toEqual([]); // not again
    expect(fs.readdirSync(dir).filter((f) => f.endsWith('.backup.json.gz'))).toHaveLength(3); // backups untouched
  }, 240000);
});
