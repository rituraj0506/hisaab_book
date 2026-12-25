/**
 * Database backup / restore (owner, 17 Dec 2026). In-memory MongoDB only: never the live one.
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const zlib = require('zlib');
const mongoose = require('mongoose');
const { backup, verifyBackup, restore, prune, fileNameFor, FILE_RE } = require('../scripts/backup_lib');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

let dir;
beforeEach(() => {
  dir = fs.mkdtempSync(path.join(os.tmpdir(), 'akf-backup-'));
});
afterEach(() => fs.rmSync(dir, { recursive: true, force: true }));

const source = () => mongoose.connection.db;
const other = (name) => mongoose.connection.client.db(name);

/** A lender with a borrower, a dealer loan, a payment and a refreshed login. */
async function someData() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name: 'Ram', address: { city: 'Rampur', district: 'Bareilly' } });
  const loan = await api().post('/api/v1/loans').set('Authorization', owner.auth).send({
    kind: 'emi',
    borrowerId: borrower.id,
    principal: 10000,
    givenOn: '2026-12-01',
    interest: { mode: 'rate', method: 'flat', ratePercent: 12, ratePer: 'loan' },
    emi: { count: 10, frequency: 'monthly' },
    assignedTo: 'Sharma Motors',
  });
  await api().post(`/api/v1/loans/${loan.body.data.loan.id}/payments`).set('Authorization', owner.auth).send({ amount: 500, mode: 'cash' });
  await api().post('/api/v1/auth/refresh').send({ refreshToken: owner.refreshToken });
  return owner;
}

/** Every document of every collection, sorted, without login sessions. */
async function dump(db) {
  const out = {};
  const names = (await db.listCollections({}, { nameOnly: true }).toArray()).map((c) => c.name).sort();
  for (const n of names) {
    const docs = await db.collection(n).find({}).sort({ _id: 1 }).toArray();
    if (docs.length) out[n] = docs.map(({ refreshSessions, ...d }) => d);
  }
  return out;
}

const gzipLines = (lines) => zlib.gzipSync(lines.map((l) => `${JSON.stringify(l)}\n`).join(''));

test('a backup is one small .json.gz file with every collection; login sessions left out', async () => {
  await someData();
  const now = new Date('2026-12-17T18:30:00Z'); // 18 Dec 00:00 in India
  const { file, counts, bytes } = await backup(source(), dir, { now });

  expect(path.basename(file)).toBe('akfinance_2026-12-18_0000.backup.json.gz');
  expect(FILE_RE.test(path.basename(file))).toBe(true);
  expect(fs.readdirSync(dir)).toEqual([path.basename(file)]); // no .part left
  expect(counts).toMatchObject({ users: 1, borrowers: 1, loans: 1 });
  expect(counts.transactions).toBe(2); // the money given + the payment

  const text = zlib.gunzipSync(fs.readFileSync(file)).toString();
  expect(text).not.toContain('refreshSessions');
  expect(text).not.toContain('tokenHash');
  expect(text).toContain('Sharma Motors');
  expect(bytes).toBeLessThan(text.length / 2); // compressed well
  expect((await verifyBackup(file)).counts).toEqual(counts);
});

test('restore into an empty database gives back every document, types and all', async () => {
  await someData();
  const { file } = await backup(source(), dir);
  const target = other('restore_check');
  await restore(target, file);

  const before = await dump(source());
  const after = await dump(target);
  expect(after).toEqual(before);
  const loan = await target.collection('loans').findOne({});
  expect(loan._id).toBeInstanceOf(mongoose.Types.ObjectId);
  expect(loan.ownerId).toBeInstanceOf(mongoose.Types.ObjectId);
  expect(loan.startDate).toBeInstanceOf(Date);
  expect(loan.installments[0].dueOn).toBeInstanceOf(Date);
  const user = await target.collection('users').findOne({});
  expect(user.refreshSessions).toBeUndefined(); // everyone logs in again
  await target.dropDatabase();
});

test('a database with data is refused without --force; --force replaces it', async () => {
  await someData();
  const { file } = await backup(source(), dir);
  const target = other('restore_force');
  await target.collection('loans').insertOne({ stray: true });

  await expect(restore(target, file)).rejects.toThrow(/not empty/);
  expect(await target.collection('loans').countDocuments()).toBe(1);

  await restore(target, file, { force: true });
  expect(await target.collection('loans').countDocuments({ stray: true })).toBe(0);
  expect(await target.collection('loans').countDocuments()).toBe(1);
  await target.dropDatabase();
});

test('a damaged or cut-off file is refused before anything is written', async () => {
  await someData();
  const { file } = await backup(source(), dir);
  const target = other('restore_damaged');

  const cut = path.join(dir, 'cut.gz');
  const bytes = fs.readFileSync(file);
  fs.writeFileSync(cut, bytes.subarray(0, Math.floor(bytes.length / 2)));
  await expect(restore(target, cut)).rejects.toThrow(/damaged|incomplete/);

  const noEnd = path.join(dir, 'noend.gz');
  fs.writeFileSync(noEnd, gzipLines([
    { format: 'akfinance-backup', version: 1, createdAt: '2026-12-17T00:00:00Z', db: 'x' },
    { c: 'loans', d: { _id: { $oid: '64b000000000000000000001' } } },
  ]));
  await expect(restore(target, noEnd)).rejects.toThrow(/incomplete/);

  const wrongCount = path.join(dir, 'count.gz');
  fs.writeFileSync(wrongCount, gzipLines([
    { format: 'akfinance-backup', version: 1, createdAt: '2026-12-17T00:00:00Z', db: 'x' },
    { c: 'loans', d: { _id: { $oid: '64b000000000000000000001' } } },
    { end: true, counts: { loans: 2 } },
  ]));
  await expect(restore(target, wrongCount)).rejects.toThrow(/loans: 1 of 2/);

  const notOurs = path.join(dir, 'other.gz');
  fs.writeFileSync(notOurs, gzipLines([{ hello: 'world' }]));
  await expect(verifyBackup(notOurs)).rejects.toThrow(/not an AK Finance backup/);

  expect(await dump(target)).toEqual({});
});

test('an empty database backs up and restores fine', async () => {
  const { file, counts } = await backup(source(), dir);
  expect(Object.values(counts).every((n) => n === 0)).toBe(true);
  await expect(verifyBackup(file)).resolves.toBeTruthy();
});

test('prune keeps the newest 30 and the newest of every month for ever (owner, 25 Dec 2026); nothing else is touched', () => {
  const names = [];
  // Daily backups for 60 days back from 17 Dec 2026, and two a month for 10 years before that.
  for (let d = 0; d < 60; d += 1) names.push(fileNameFor(new Date(Date.UTC(2026, 11, 17 - d, 18))));
  for (let m = 3; m <= 122; m += 1) {
    names.push(fileNameFor(new Date(Date.UTC(2026, 11 - m, 5, 18))));
    names.push(fileNameFor(new Date(Date.UTC(2026, 11 - m, 20, 18))));
  }
  for (const n of names) fs.writeFileSync(path.join(dir, n), 'x');
  fs.writeFileSync(path.join(dir, 'notes.txt'), 'mine');
  fs.writeFileSync(path.join(dir, 'backup.log'), 'log');

  const gone = prune(dir);
  const left = fs.readdirSync(dir).filter((f) => FILE_RE.test(f)).sort().reverse();
  const monthOf = (f) => f.match(FILE_RE)[1].slice(0, 7);
  const newestOfMonth = new Map();
  for (const n of [...names].sort()) newestOfMonth.set(monthOf(n), n); // the last one wins

  expect(fs.existsSync(path.join(dir, 'notes.txt'))).toBe(true);
  expect(fs.existsSync(path.join(dir, 'backup.log'))).toBe(true);
  expect(left.slice(0, 30)).toEqual([...names].sort().reverse().slice(0, 30));
  for (const n of newestOfMonth.values()) expect(left).toContain(n); // every month, 10 years back
  expect(new Set(left.map(monthOf)).size).toBe(newestOfMonth.size);
  // newest 30 (all in Nov–Dec 2026) + the newest of each older month; nothing in between
  const older = [...newestOfMonth.values()].filter((n) => !left.slice(0, 30).includes(n));
  expect(left.length).toBe(30 + older.length);
  expect(left).not.toContain(fileNameFor(new Date(Date.UTC(2020, 5, 5, 18)))); // 5 Jun 2020: not the month's newest
  expect(gone.length + left.length).toBe(names.length);
  expect(prune(dir)).toEqual([]); // running again deletes nothing
});
