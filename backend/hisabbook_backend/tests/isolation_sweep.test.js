/**
 * Module 13 (whole app) — one sweep over EVERY API route:
 *  1. the list below is the full list (a new route fails this test until it is added here);
 *  2. without login every route but register / login / refresh / logout answers 401;
 *  3. lender B, using lender A's ids, gets 404 on every route with an id, never sees A's
 *     names, mobiles or loan numbers anywhere, and A's data does not change at all.
 */
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const PUBLIC = new Set(['POST /auth/register', 'POST /auth/login', 'POST /auth/refresh', 'POST /auth/logout']);

/** Every route, with a body that would be valid, so only ownership can refuse it. */
const ROUTES = [
  ['POST', '/auth/register', () => ({})],
  ['POST', '/auth/login', () => ({})],
  ['POST', '/auth/refresh', () => ({})],
  ['POST', '/auth/logout', () => ({})],
  ['GET', '/auth/me'],
  ['POST', '/auth/change-password', () => ({ currentPassword: 'Not-their-pass1', newPassword: 'NewSecret@456' })],
  ['GET', '/users/me'],
  ['PATCH', '/users/me', () => ({ name: 'Changed Name' })],
  ['POST', '/borrowers', () => ({ name: 'New One', mobile: '9000000123' })],
  ['GET', '/borrowers'],
  ['GET', '/borrowers/:borrowerId'],
  ['GET', '/borrowers/:borrowerId/statement'],
  ['PATCH', '/borrowers/:borrowerId', () => ({ name: 'Hacked' })],
  ['DELETE', '/borrowers/:borrowerId'],
  ['POST', '/borrowers/:deletedBorrowerId/restore', () => ({})],
  ['GET', '/borrowers/:borrowerId/loans'],
  ['POST', '/loans/preview', (a) => ({ ...emi(a.borrowerId) })],
  ['GET', '/loans/next-number'],
  ['GET', '/loans/counts'],
  ['GET', '/loans/dealers'],
  ['POST', '/loans', (a) => emi(a.borrowerId)],
  ['GET', '/loans'],
  ['GET', '/loans/:loanId'],
  ['PATCH', '/loans/:loanId/asset', () => ({ vehicleNumber: 'HR26XY0001' })],
  ['PUT', '/loans/:loanId', (a) => ({ ...emi(a.borrowerId), principal: 99999 })],
  ['POST', '/loans/:loanId/payments/preview', () => ({ amount: 100 })],
  ['POST', '/loans/:loanId/payments', () => ({ amount: 100, mode: 'cash' })],
  ['POST', '/loans/:loanId/payments/:paymentId/undo', () => ({ reason: 'Not mine' })],
  ['POST', '/loans/:loanId/penalties', () => ({ action: 'add', amount: 10, kishtNo: 1, reason: 'Not mine' })],
  ['GET', '/loans/:loanId/settlement'],
  ['POST', '/loans/:loanId/settle', () => ({ mode: 'cash' })],
  ['POST', '/loans/:loanId/cancel', () => ({ reason: 'Not mine' })],
  ['GET', '/loans/:loanId/transactions'],
  ['GET', '/loans/:loanId/statement'],
  ['GET', '/collections'],
  ['GET', '/collections/dues'],
  ['GET', '/dashboard'],
  ['GET', '/dashboard/summary'],
  ['GET', '/reports/kamai'],
  ['GET', '/reports/par'],
  ['GET', `/reports/statement?type=collection&from=${addDays(TODAY, -60)}&to=${TODAY}`],
  ['GET', '/reports/monthly'],
  ['GET', `/reports/employees?who=all&from=${addDays(TODAY, -60)}&to=${TODAY}`],
  ['POST', '/employees', () => ({ name: 'New Employee', mobile: '9000000456' })],
  ['GET', '/employees'],
  ['GET', '/employees/late-borrowers'],
  ['POST', '/employees/assign', (a) => ({ borrowerIds: [a.borrowerId], employeeId: null })],
  ['GET', '/staff/home'],
  ['GET', '/staff/borrowers'],
  ['POST', '/staff/borrowers', () => ({ name: 'New Person', mobile: '9000000789' })],
  ['GET', '/staff/borrowers/:borrowerId'],
  ['POST', '/staff/loans/:loanId/collections', () => ({ amount: 100, mode: 'cash' })],
  ['GET', '/staff/collections'],
  ['GET', '/staff/reports?type=overdue'],
  ['POST', '/staff/collections/:requestId/cancel', () => ({})],
  ['GET', '/collection-requests'],
  ['POST', '/collection-requests/:requestId/approve', () => ({})],
  ['POST', '/collection-requests/:requestId/reject', () => ({ reason: 'Not mine' })],
  ['GET', '/employees/:employeeId'],
  ['PATCH', '/employees/:employeeId', () => ({ name: 'Hacked' })],
  ['POST', '/employees/:employeeId/disable', () => ({})],
  ['POST', '/employees/:employeeId/enable', () => ({})],
  ['POST', '/employees/:employeeId/reset-password', () => ({})],
];

const emi = (borrowerId) => ({
  kind: 'emi',
  borrowerId,
  principal: 10000,
  givenOn: addDays(TODAY, -20),
  interest: { mode: 'rate', ratePercent: 12, ratePer: 'loan' },
  emi: { count: 5, frequency: 'weekly' },
  penalty: { amount: 50, graceDays: 0 },
});

/** Routes as written in the route files (method + full path, no query). */
function routesInCode() {
  const base = path.join(__dirname, '../src');
  const mounts = {};
  const index = fs.readFileSync(path.join(base, 'routes/index.js'), 'utf8');
  for (const m of index.matchAll(/const (\w+) = require\('\.\.\/modules\/([\w/.]+)'\)/g)) mounts[m[1]] = { file: m[2] };
  for (const m of index.matchAll(/router\.use\('([^']+)', (\w+)\)/g)) mounts[m[2]].at = m[1];
  const out = [];
  for (const { file, at } of Object.values(mounts)) {
    const src = fs.readFileSync(path.join(base, 'modules', `${file}.js`), 'utf8');
    for (const m of src.matchAll(/router\.(get|post|patch|put|delete)\(\s*'([^']*)'/g)) {
      out.push(`${m[1].toUpperCase()} ${at}${m[2] === '/' ? '' : m[2]}`);
    }
  }
  return out.sort();
}

const fill = (p, ids) => p
  .replace(':deletedBorrowerId', ids.deletedBorrowerId)
  .replace(':borrowerId', ids.borrowerId)
  .replace(':loanId', ids.loanId)
  .replace(':paymentId', ids.paymentId)
  .replace(':employeeId', ids.employeeId)
  .replace(':requestId', ids.requestId ?? new mongoose.Types.ObjectId().toString());

function call(method, url, token, body) {
  let req = api()[method.toLowerCase()](`/api/v1${url}`);
  if (token) req = req.set('Authorization', token);
  if (method !== 'GET' && method !== 'DELETE') req = req.send(body ?? {});
  return req;
}

/** Everything of lender A in the database, to prove nothing changed. */
async function snapshot(ownerId) {
  const out = {};
  for (const name of ['borrowers', 'loans', 'transactions', 'users', 'collection_requests']) {
    const filter = name === 'users' ? { $or: [{ _id: new mongoose.Types.ObjectId(ownerId) }, { ownerId: new mongoose.Types.ObjectId(ownerId) }] } : { ownerId: new mongoose.Types.ObjectId(ownerId) };
    const docs = await mongoose.connection.db.collection(name).find(filter).sort({ _id: 1 }).toArray();
    out[name] = JSON.stringify(docs.map(({ refreshSessions, lastLoginAt, ...d }) => d));
  }
  return out;
}

test('the list above has every route in the code (add new routes here)', () => {
  const listed = ROUTES.map(([m, p]) => `${m} ${p.split('?')[0].replace(':deletedBorrowerId', ':borrowerId')}`).sort();
  expect(listed).toEqual(routesInCode());
});

test('without login: 401 on every route except register / login / refresh / logout', async () => {
  const ids = { borrowerId: new mongoose.Types.ObjectId().toString(), deletedBorrowerId: new mongoose.Types.ObjectId().toString(), loanId: new mongoose.Types.ObjectId().toString(), paymentId: new mongoose.Types.ObjectId().toString(), employeeId: new mongoose.Types.ObjectId().toString() };
  for (const [method, p, body] of ROUTES) {
    const key = `${method} ${p.split('?')[0]}`;
    if (PUBLIC.has(key)) continue;
    const res = await call(method, fill(p, ids), null, body?.(ids));
    expect([key, res.status]).toEqual([key, 401]);
  }
});

test("lender B with lender A's ids: 404 everywhere, never A's data, A unchanged", async () => {
  // Lender A: a borrower with a loan and a payment, and a deleted borrower.
  const a = await registerOwner({ name: 'Lender A' });
  const borrower = await createBorrower(a, { name: 'Zorawar Secretname', mobile: '9123499999' });
  const loanRes = await api().post('/api/v1/loans').set('Authorization', a.auth).send({ ...emi(borrower.id), loanNumber: 'SECRETA-1', assignedTo: 'Dealer Secretname' });
  const loan = loanRes.body.data.loan;
  const payRes = await api().post(`/api/v1/loans/${loan.id}/payments`).set('Authorization', a.auth).send({ amount: 500, mode: 'cash' });
  const gone = await createBorrower(a, { name: 'Vanished Secretname', mobile: '9123488888' });
  await api().post('/api/v1/loans').set('Authorization', a.auth).send(emi(gone.id)).then(async (r) => {
    const l = r.body.data.loan;
    await api().post(`/api/v1/loans/${l.id}/cancel`).set('Authorization', a.auth).send({ reason: 'Wrong loan' });
  });
  await api().delete(`/api/v1/borrowers/${gone.id}`).set('Authorization', a.auth);
  const employee = await createEmployee(a, { name: 'Worker Secretname', mobile: '9123477777' });
  await api().post('/api/v1/employees/assign').set('Authorization', a.auth).send({ borrowerIds: [borrower.id], employeeId: employee.id });
  const waiting = await api().post(`/api/v1/staff/loans/${loan.id}/collections`).set('Authorization', employee.auth).send({ amount: 100, mode: 'cash' });
  const requestId = waiting.body.data.collection.id;
  const ids = { borrowerId: borrower.id, deletedBorrowerId: gone.id, loanId: loan.id, paymentId: payRes.body.data.payment.id, employeeId: employee.id, requestId };
  const secrets = ['9123477777', employee.id, 'Secretname', '9123499999', '9123488888', 'SECRETA-1', borrower.id, loan.id, gone.id, requestId];

  // Lender B has a borrower of their own, so lists are not simply empty.
  const b = await registerOwner({ name: 'Lender B' });
  const bBorrower = await createBorrower(b, { name: 'B Person' });
  const before = await snapshot(a.user.id);

  for (const [method, p, body] of ROUTES) {
    const key = `${method} ${p.split('?')[0]}`;
    if (PUBLIC.has(key)) continue;
    const hasId = /:(\w*[bB]orrowerId|loanId|paymentId|employeeId|requestId)/.test(p);
    // Body routes that take a borrower in the body use A's borrower too.
    const res = await call(method, fill(p, ids), b.auth, body?.({ borrowerId: borrower.id }));
    if (p.startsWith('/staff')) {
      expect([key, res.status, res.body.code]).toEqual([key, 403, 'STAFF_ONLY']);
    } else if (hasId || key === 'POST /loans' || key === 'POST /loans/preview' || key === 'POST /employees/assign') {
      expect([key, res.status]).toEqual([key, 404]);
    } else {
      expect([key, res.status < 500]).toEqual([key, true]);
    }
    const text = JSON.stringify(res.body);
    for (const s of secrets) expect([key, text.includes(s)]).toEqual([key, false]);
  }

  expect(await snapshot(a.user.id)).toEqual(before);
  expect(bBorrower).toBeTruthy();
}, 180000);

test("an employee login: 403 on every lender route, even with their own lender's ids; nothing changes", async () => {
  const a = await registerOwner({ name: 'Lender A' });
  const borrower = await createBorrower(a, { name: 'Zorawar Secretname' });
  const loan = (await api().post('/api/v1/loans').set('Authorization', a.auth).send(emi(borrower.id))).body.data.loan;
  const payment = (await api().post(`/api/v1/loans/${loan.id}/payments`).set('Authorization', a.auth).send({ amount: 500, mode: 'cash' })).body.data.payment;
  const employee = await createEmployee(a);
  const ids = { borrowerId: borrower.id, deletedBorrowerId: borrower.id, loanId: loan.id, paymentId: payment.id, employeeId: employee.id };
  // What an employee may use of the routes above; everything else must refuse.
  const allowed = new Set(['GET /auth/me', 'POST /auth/change-password', 'GET /users/me']);
  const before = await snapshot(a.user.id);

  for (const [method, p, body] of ROUTES) {
    const key = `${method} ${p.split('?')[0]}`;
    if (PUBLIC.has(key) || allowed.has(key) || p.startsWith('/staff')) continue; // /staff: staff.test.js
    const res = await call(method, fill(p, ids), employee.auth, body?.(ids));
    expect([key, res.status, res.body.code]).toEqual([key, 403, 'OWNER_ONLY']);
    expect(res.body.data).toBeUndefined();
  }
  expect(await snapshot(a.user.id)).toEqual(before);
}, 180000);
