/**
 * Employee panel, Feature 2: the lender gives borrowers to employees, and switches features on
 * or off for each employee.
 */
const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee } = require('./helpers');
const Borrower = require('../src/modules/borrowers/borrower.model');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const as = (who, method, url, body) => {
  const req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  return body ? req.send(body) : req;
};
const assign = (owner, borrowerIds, employeeId) => as(owner, 'post', '/employees/assign', { borrowerIds, employeeId });
const collectorOf = async (owner, id) => (await as(owner, 'get', `/borrowers/${id}`)).body.data.borrower.collector;
const counts = async (owner) => {
  const { items, unassigned } = (await as(owner, 'get', '/employees')).body.data;
  return { ...Object.fromEntries(items.map((e) => [e.name, e.borrowers])), unassigned };
};

test("the owner's example: 200 borrowers, 50 / 90 / 60 to three employees", async () => {
  const owner = await registerOwner();
  const [a, b, c] = [
    await createEmployee(owner, { name: 'First' }),
    await createEmployee(owner, { name: 'Second' }),
    await createEmployee(owner, { name: 'Third' }),
  ];
  const docs = await Borrower.insertMany(
    Array.from({ length: 200 }, (_, i) => ({ ownerId: owner.user.id, name: `B${i}`, mobile: `9${String(i).padStart(9, '0')}` })),
  );
  const ids = docs.map((d) => String(d._id));
  expect(await counts(owner)).toEqual({ First: 0, Second: 0, Third: 0, unassigned: 200 });

  for (const [from, to, e] of [[0, 50, a], [50, 140, b], [140, 200, c]]) {
    const res = await assign(owner, ids.slice(from, to), e.id);
    expect([res.status, res.body.data.changed]).toEqual([200, to - from]);
  }
  expect(await counts(owner)).toEqual({ First: 50, Second: 90, Third: 60, unassigned: 0 });
  const page = await as(owner, 'get', '/borrowers?limit=50');
  expect(page.body.data.items[0].collector).toEqual({ id: c.id, name: 'Third', active: true });
});

test('move, take back, same again: one employee at a time, history says who and when', async () => {
  const owner = await registerOwner();
  const a = await createEmployee(owner, { name: 'Amit' });
  const b = await createEmployee(owner, { name: 'Bina' });
  const x = await createBorrower(owner);
  expect(await collectorOf(owner, x.id)).toBeNull();

  await assign(owner, [x.id, x.id], a.id); // the same id twice counts once
  expect((await assign(owner, [x.id], a.id)).body.data.changed).toBe(0);
  expect((await assign(owner, [x.id], b.id)).body.data.changed).toBe(1);
  expect((await collectorOf(owner, x.id)).name).toBe('Bina');
  expect(await counts(owner)).toEqual({ Amit: 0, Bina: 1, unassigned: 0 });
  await assign(owner, [x.id], null);
  expect(await collectorOf(owner, x.id)).toBeNull();

  const { history } = (await as(owner, 'get', `/borrowers/${x.id}`)).body.data.borrower;
  expect(history.map((h) => h.changes[0])).toEqual([
    { field: 'collector', from: 'Bina', to: null },
    { field: 'collector', from: 'Amit', to: 'Bina' },
    { field: 'collector', from: null, to: 'Amit' },
  ]);
});

test("another lender's borrower or employee: 404 and nothing changes, not even for the own ones sent along", async () => {
  const mine = await registerOwner();
  const other = await registerOwner();
  const e = await createEmployee(mine);
  const otherE = await createEmployee(other);
  const x = await createBorrower(mine);
  const theirs = await createBorrower(other);
  expect((await assign(mine, [x.id, theirs.id], e.id)).status).toBe(404);
  expect((await assign(mine, [x.id], otherE.id)).status).toBe(404);
  expect((await assign(mine, [x.id], mine.user.id)).status).toBe(404); // the lender is not an employee
  expect(await collectorOf(mine, x.id)).toBeNull();
  expect(await collectorOf(other, theirs.id)).toBeNull();
});

test('bad requests: nobody chosen, too many, employee missing', async () => {
  const owner = await registerOwner();
  const x = await createBorrower(owner);
  const id = () => new mongoose.Types.ObjectId().toString();
  expect((await assign(owner, [], null)).status).toBe(400);
  expect((await assign(owner, Array.from({ length: 501 }, id), null)).status).toBe(400);
  // Forgetting employeeId must not quietly mean "nobody".
  expect((await assign(owner, [x.id], undefined)).status).toBe(400);
});

test('login turned off: keeps the borrowers (shown as not active), gets no new ones', async () => {
  const owner = await registerOwner();
  const e = await createEmployee(owner, { name: 'Amit' });
  const x = await createBorrower(owner);
  const y = await createBorrower(owner);
  await assign(owner, [x.id], e.id);
  const off = await as(owner, 'post', `/employees/${e.id}/disable`);
  expect(off.body.data.employee.borrowers).toBe(1);
  expect(await collectorOf(owner, x.id)).toEqual({ id: e.id, name: 'Amit', active: false });
  const res = await assign(owner, [y.id], e.id);
  expect([res.status, res.body.code]).toEqual([409, 'EMPLOYEE_OFF']);
  expect((await assign(owner, [x.id], null)).status).toBe(200); // can be taken back
});

test('deleted borrowers are not counted and cannot be assigned; editing keeps the employee', async () => {
  const owner = await registerOwner();
  const e = await createEmployee(owner, { name: 'Amit' });
  const x = await createBorrower(owner);
  const gone = await createBorrower(owner);
  await assign(owner, [x.id, gone.id], e.id);
  await Borrower.updateOne({ _id: gone.id }, { $set: { archivedAt: new Date() } });
  expect(await counts(owner)).toEqual({ Amit: 1, unassigned: 0 });
  expect((await assign(owner, [gone.id], null)).status).toBe(404);
  // collectorId cannot be changed through the borrower form.
  const res = await as(owner, 'patch', `/borrowers/${x.id}`, { name: 'New Name', collectorId: null });
  expect(res.body.data.borrower.collector.name).toBe('Amit');
});

test("the dealer on a loan (\"Assigned to\") is a different thing and does not change", async () => {
  const owner = await registerOwner();
  const e = await createEmployee(owner);
  const x = await createBorrower(owner);
  const loan = (await as(owner, 'post', '/loans', {
    kind: 'emi', borrowerId: x.id, principal: 10000, givenOn: '2026-12-01', interest: { mode: 'rate', ratePercent: 12, ratePer: 'loan' },
    emi: { count: 5, frequency: 'weekly' }, assignedTo: 'Sharma Motors',
  })).body.data.loan;
  await assign(owner, [x.id], e.id);
  expect((await as(owner, 'get', `/loans/${loan.id}`)).body.data.loan).toMatchObject({ assignedTo: 'Sharma Motors' });
});

test('feature switches: starting values, change one, the employee gets them', async () => {
  const owner = await registerOwner();
  const e = await createEmployee(owner);
  const start = { overview: true, collectPayment: true, overdue: true, addBorrower: false, downloadReports: false };
  expect((await as(owner, 'get', `/employees/${e.id}`)).body.data.employee.permissions).toEqual(start);

  const res = await as(owner, 'patch', `/employees/${e.id}`, { permissions: { addBorrower: true, profit: true } });
  expect(res.body.data.employee.permissions).toEqual({ ...start, addBorrower: true }); // unknown ones dropped
  await as(owner, 'patch', `/employees/${e.id}`, { permissions: { overdue: false } });
  expect((await as(e, 'get', '/auth/me')).body.data.user.permissions).toEqual({ ...start, addBorrower: true, overdue: false });

  const made = await as(owner, 'post', '/employees', { name: 'New', mobile: '9123456780', permissions: { overview: false } });
  expect(made.body.data.employee.permissions).toEqual({ ...start, overview: false });
  expect(JSON.stringify(made.body)).not.toMatch(/passwordHash|\$2[aby]\$/);
  expect(owner.user.permissions).toBeUndefined();
});
