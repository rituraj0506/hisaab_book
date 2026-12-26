/**
 * Employee panel, Feature 8: an employee adds a borrower. Saved at once and assigned to them;
 * the lender sees who added it; a number already in use never tells whose it is.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee, validAadhaar } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const Borrower = require('../src/modules/borrowers/borrower.model');

beforeAll(async () => {
  await startDb();
  await Borrower.init(); // the unique Aadhaar / PAN indexes
});
afterAll(stopDb);
beforeEach(clearDb);

const ALL_ON = { overview: true, collectPayment: true, overdue: true, addBorrower: true };
const as = (who, method, url, body) => {
  const req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  return body ? req.send(body) : req;
};
const add = (who, body) => as(who, 'post', '/staff/borrowers', body);
const PERSON = { name: 'New Person', mobile: '9123400001' };

async function setup() {
  const owner = await registerOwner();
  const e = await createEmployee(owner, { permissions: ALL_ON });
  return { owner, e };
}
const emi = (borrowerId) => ({
  kind: 'emi', borrowerId, principal: 10000, givenOn: todayInIndia(),
  interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 5, frequency: 'weekly' },
});

test('saved at once, assigned to the employee; the lender sees who added it', async () => {
  const { owner, e } = await setup();
  const aadhaar = validAadhaar();
  const res = await add(e, { ...PERSON, aadhaar, pan: 'ABCPE1234F', address: { line: 'House 1', city: 'Rampur' } });
  expect(res.status).toBe(201);
  const { borrower } = res.body.data;
  expect(borrower).toMatchObject({ name: 'New Person', openLoans: 0, loans: [], address: { city: 'Rampur' } });
  // Not even their own entry comes back with Aadhaar or PAN.
  expect(JSON.stringify(res.body)).not.toMatch(new RegExp(`${aadhaar}|ABCPE1234F|addedBy|notes`));
  expect((await as(e, 'get', '/staff/borrowers')).body.data.items.map((b) => b.id)).toEqual([borrower.id]);

  const who = { id: e.id, name: e.name, active: true };
  const one = (await as(owner, 'get', `/borrowers/${borrower.id}`)).body.data.borrower;
  expect(one).toMatchObject({ aadhaar, pan: 'ABCPE1234F', collector: who, addedBy: who });
  expect((await as(owner, 'get', '/borrowers')).body.data.items[0].addedBy).toEqual(who);
  // The lender gives the loan as usual.
  expect((await as(owner, 'post', '/loans', emi(borrower.id))).status).toBe(201);
});

test('"Added by" stays after a move, an edit and a disabled login; null when the lender added them', async () => {
  const { owner, e } = await setup();
  const { id } = (await add(e, PERSON)).body.data.borrower;
  const own = await createBorrower(owner, { name: 'By Lender' });
  await as(owner, 'post', '/employees/assign', { borrowerIds: [id], employeeId: null });
  await as(owner, 'patch', `/borrowers/${id}`, { name: 'Fixed Name' });
  expect((await as(owner, 'post', `/employees/${e.id}/disable`)).status).toBe(200);
  const b = (await as(owner, 'get', `/borrowers/${id}`)).body.data.borrower;
  expect(b).toMatchObject({ name: 'Fixed Name', collector: null, addedBy: { id: e.id, name: e.name, active: false } });
  expect((await as(owner, 'get', `/borrowers/${own.id}`)).body.data.borrower.addedBy).toBeNull();
});

test('Aadhaar or PAN in use, live or deleted: refused, without whose it is', async () => {
  const { owner, e } = await setup();
  const live = await createBorrower(owner, { name: 'Zorawar Secretname', aadhaar: validAadhaar(), pan: 'ABCPE1234F' });
  const gone = await createBorrower(owner, { name: 'Vanished Secretname', aadhaar: validAadhaar('34567890123') });
  await Borrower.updateOne({ _id: gone.id }, { $set: { archivedAt: new Date() } });
  for (const body of [{ aadhaar: live.aadhaar }, { pan: 'abcpe1234f' }, { aadhaar: gone.aadhaar }]) {
    const res = await add(e, { ...PERSON, ...body, confirmNew: true });
    expect([res.status, res.body.code]).toEqual([409, 'BORROWER_EXISTS']);
    expect(res.body.message).toBe(
      `A borrower with this ${body.pan ? 'PAN' : 'Aadhaar'} number is already saved. Ask your lender.`,
    );
    expect(res.body.data).toBeUndefined();
  }
  expect(await Borrower.countDocuments()).toBe(2);
});

test('mobile in use, live or deleted: asks first, the same words for both; confirmNew adds', async () => {
  const { owner, e } = await setup();
  await createBorrower(owner, { name: 'Zorawar Secretname', mobile: '9123400001' });
  const gone = await createBorrower(owner, { name: 'Vanished Secretname', mobile: '9123400002' });
  await Borrower.updateOne({ _id: gone.id }, { $set: { archivedAt: new Date() } });
  const answers = [];
  for (const mobile of ['9123400001', '9123400002']) {
    const res = await add(e, { ...PERSON, mobile });
    expect([res.status, res.body.code]).toEqual([409, 'BORROWER_MOBILE_EXISTS']);
    answers.push(JSON.stringify(res.body));
  }
  expect(answers[0]).toBe(answers[1]);
  expect(answers[0]).not.toMatch(/Secretname|delete/i);
  expect((await add(e, { ...PERSON, confirmNew: true })).status).toBe(201);
  // Another lender's borrower with the number does not matter.
  const other = await createEmployee(await registerOwner(), { permissions: ALL_ON });
  expect((await add(other, PERSON)).status).toBe(201);
});

test('two at the same moment with one Aadhaar: one is saved', async () => {
  const { e } = await setup();
  const aadhaar = validAadhaar();
  const res = await Promise.all(['9123400001', '9123400002'].map((mobile) => add(e, { ...PERSON, mobile, aadhaar })));
  expect(res.map((r) => r.status).sort()).toEqual([201, 409]);
  expect(res.find((r) => r.status === 409).body.code).toBe('BORROWER_EXISTS');
});

test('switched off: refused; owner, addedBy and notes from the phone are ignored; bad details refused', async () => {
  const { owner, e } = await setup();
  const off = await createEmployee(owner);
  const refused = await add(off, PERSON);
  expect([refused.status, refused.body.code]).toEqual([403, 'FEATURE_OFF']);
  expect((await add(owner, PERSON)).body.code).toBe('STAFF_ONLY');
  expect((await add(e, { name: 'New Person', mobile: '123' })).status).toBe(400);
  expect(await Borrower.countDocuments()).toBe(0);

  const stranger = await registerOwner();
  await add(e, { ...PERSON, ownerId: stranger.user.id, addedBy: off.id, collectorId: off.id, notes: 'x' });
  const saved = await Borrower.findOne().lean();
  expect([saved.ownerId, saved.addedBy, saved.collectorId].map(String)).toEqual([owner.user.id, e.id, e.id]);
  expect(saved.notes).toBeUndefined();
});

test('the employee cannot edit, delete or restore the one they added, or give a loan', async () => {
  const { e } = await setup();
  const { id } = (await add(e, PERSON)).body.data.borrower;
  for (const [method, url, body] of [
    ['patch', `/borrowers/${id}`, { name: 'Changed' }],
    ['delete', `/borrowers/${id}`],
    ['post', `/borrowers/${id}/restore`, {}],
    ['post', '/borrowers', PERSON],
    ['post', '/loans', emi(id)],
  ]) {
    const res = await as(e, method, url, body);
    expect([url, res.status, res.body.code]).toEqual([url, 403, 'OWNER_ONLY']);
  }
  expect((await Borrower.findById(id).lean()).name).toBe('New Person');
});
