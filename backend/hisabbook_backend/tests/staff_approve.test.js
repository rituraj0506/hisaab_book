/**
 * Employee panel, Feature 5: the lender approves or rejects a collection. Approving is the same
 * as the lender saving that payment, once, on the day it was collected.
 */
const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');
const Transaction = require('../src/modules/transactions/transaction.model');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);
afterEach(() => jest.restoreAllMocks());

const TODAY = todayInIndia();
const as = (who, method, url, body) => {
  const req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  return body ? req.send(body) : req;
};
const get = async (who, url) => {
  const res = await as(who, 'get', url);
  if (res.status !== 200) throw new Error(`${url}: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data;
};
const collect = async (e, loan, body = {}) => {
  const res = await as(e, 'post', `/staff/loans/${loan.id}/collections`, { amount: 2200, mode: 'cash', ...body });
  if (res.status !== 201) throw new Error(JSON.stringify(res.body));
  return res.body.data.collection;
};
const approve = (o, c) => as(o, 'post', `/collection-requests/${c.id}/approve`);
const reject = (o, c, reason = 'Cash not received') => as(o, 'post', `/collection-requests/${c.id}/reject`, { reason });
const payments = async (o, loan) => (await get(o, `/loans/${loan.id}/transactions`)).items.filter((t) => t.type === 'payment');
const loanOf = async (o, loan) => (await get(o, `/loans/${loan.id}`)).loan;

/** 5 weekly EMIs of 2 200, given 21 days ago: due -14, -7, today; penalty 50 each late one. */
async function giveLoan(owner, borrower) {
  const res = await as(owner, 'post', '/loans', {
    kind: 'emi', borrowerId: borrower.id, principal: 10000, givenOn: addDays(TODAY, -21),
    interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 5, frequency: 'weekly' },
    penalty: { amount: 50, graceDays: 0 },
  });
  return res.body.data.loan;
}
async function setup() {
  const owner = await registerOwner({ name: 'Ramesh Traders' });
  const e = await createEmployee(owner, { name: 'Suresh Collector' });
  const borrower = await createBorrower(owner, { name: 'Late Person' });
  const loan = await giveLoan(owner, borrower);
  await as(owner, 'post', '/employees/assign', { borrowerIds: [borrower.id], employeeId: e.id });
  return { owner, e, borrower, loan };
}

test('approving equals the same payment saved by the lender: split, balance, receipt, loan', async () => {
  const { owner, e, borrower, loan } = await setup();
  const twin = await giveLoan(owner, borrower);
  const body = { amount: 3000.5, mode: 'upi', note: 'UPI 55', date: addDays(TODAY, -3) };
  const c = await collect(e, loan, body);
  const res = await approve(owner, c);
  expect(res.status).toBe(200);
  expect(res.body.data.collection).toMatchObject({ id: c.id, status: 'approved', receiptNo: 'C-0001' });
  expect((await as(owner, 'post', `/loans/${twin.id}/payments`, body)).status).toBe(201);

  const [mine] = await payments(owner, loan);
  const [theirs] = await payments(owner, twin);
  const same = ({ id, createdAt, receiptNo, collectedBy, ...rest }) => rest;
  expect(same(mine)).toEqual(same(theirs));
  expect([mine.receiptNo, theirs.receiptNo]).toEqual(['R-0001', 'R-0002']);
  expect(mine.collectedBy).toEqual({ employeeId: e.id, name: 'Suresh Collector', receiptNo: 'C-0001' });
  expect(theirs.collectedBy).toBeNull();
  const strip = ({ id, loanNumber, createdAt, updatedAt, assetHistory, ...rest }) => rest;
  expect(strip(await loanOf(owner, loan))).toEqual(strip(await loanOf(owner, twin)));

  expect((await get(e, '/staff/collections')).items[0].status).toBe('approved');
  expect((await get(e, '/staff/home')).home.waiting.count).toBe(0);
});

test('approved late: no penalty for the days it waited', async () => {
  const { owner, e, loan } = await setup();
  // Paid on the due date of the first EMI; approved 14 days later.
  await approve(owner, await collect(e, loan, { date: addDays(TODAY, -14) }));
  const l = await loanOf(owner, loan);
  expect([l.penaltyLeft, l.overdueCount]).toEqual([50, 1]); // only the second EMI is late
});

test('list: how much is more than what is due now, only for the lender', async () => {
  const { owner, e, loan } = await setup(); // 6 600 due now, 100 penalty
  const above = async () => (await get(owner, '/collection-requests')).items.map((i) => [i.amount, i.aboveDue]);
  await reject(owner, await collect(e, loan, { amount: 7000.5 }));
  expect((await get(owner, '/collection-requests?status=rejected')).items[0]).not.toHaveProperty('aboveDue');
  await collect(e, loan, { amount: 4000 });
  await collect(e, loan, { amount: 2600 });
  await collect(e, loan, { amount: 100, purpose: 'penalty' });
  expect(await above()).toEqual([[4000, 0], [2600, 0], [100, 0]]);
  // The lender takes 2 200 of the same due: now 2 200 of the later one is too much.
  await as(owner, 'post', `/loans/${loan.id}/payments`, { amount: 2200, mode: 'cash', date: TODAY });
  expect(await above()).toEqual([[4000, 0], [2600, 2200], [100, 0]]);
  expect((await get(e, '/staff/collections')).items[0]).not.toHaveProperty('aboveDue');

  const other = await giveLoan(owner, { id: loan.borrower.id });
  await collect(e, other, { amount: 7000.5 });
  expect((await above()).at(-1)).toEqual([7000.5, 400.5]);
});

test('list: waiting oldest first, totals per employee, filters; Home count', async () => {
  const { owner, e, loan } = await setup();
  const e2 = await createEmployee(owner, { name: 'Bina Collector' });
  const b2 = await createBorrower(owner);
  const loan2 = await giveLoan(owner, b2);
  await as(owner, 'post', '/employees/assign', { borrowerIds: [b2.id], employeeId: e2.id });
  await collect(e, loan, { amount: 100 });
  await collect(e2, loan2, { amount: 300 });
  const third = await collect(e, loan, { amount: 50.5 });

  const data = await get(owner, '/collection-requests');
  expect(data.items.map((i) => i.receiptNo)).toEqual(['C-0001', 'C-0002', 'C-0003']);
  expect(data.items[0]).toMatchObject({ employeeId: e.id, employeeName: 'Suresh Collector', status: 'pending' });
  expect(data.waiting).toEqual([
    { employeeId: e2.id, name: 'Bina Collector', count: 1, amount: 300 },
    { employeeId: e.id, name: 'Suresh Collector', count: 2, amount: 150.5 },
  ]);
  expect((await get(owner, `/collection-requests?employeeId=${e2.id}`)).items).toHaveLength(1);
  expect((await get(owner, `/collection-requests?loanId=${loan.id}`)).items).toHaveLength(2);
  expect((await get(owner, '/dashboard')).dashboard).toMatchObject({
    collectionsWaiting: { count: 3, amount: 450.5 }, collectedToday: { count: 0, amount: 0 },
  });
  await reject(owner, third);
  expect((await get(owner, '/collection-requests?status=rejected')).items.map((i) => i.reason)).toEqual(['Cash not received']);
  expect((await as(owner, 'get', '/collection-requests?status=nope')).status).toBe(400);
});

test('reject: reason needed and seen by the employee; the loan does not move; final', async () => {
  const { owner, e, loan } = await setup();
  const before = JSON.stringify(await loanOf(owner, loan));
  const c = await collect(e, loan);
  expect((await as(owner, 'post', `/collection-requests/${c.id}/reject`, { reason: ' ' })).status).toBe(400);
  expect((await reject(owner, c)).status).toBe(200);
  expect(JSON.stringify(await loanOf(owner, loan))).toBe(before);
  expect((await get(e, '/staff/collections')).items[0]).toMatchObject({ status: 'rejected', reason: 'Cash not received' });
  for (const again of [await approve(owner, c), await reject(owner, c)]) {
    expect([again.status, again.body.code]).toEqual([409, 'COLLECTION_DECIDED']);
  }
  const taken = await collect(e, loan);
  await as(e, 'post', `/staff/collections/${taken.id}/cancel`);
  expect((await approve(owner, taken)).status).toBe(409);
  expect(await payments(owner, loan)).toEqual([]);
});

test('two approvals at the same moment, and again later: one payment', async () => {
  const { owner, e, loan } = await setup();
  const c = await collect(e, loan, { amount: 11000 }); // all EMIs: a second one would not even fit
  const all = await Promise.all([approve(owner, c), approve(owner, c), approve(owner, c)]);
  expect(all.map((r) => r.status)).toEqual([200, 200, 200]);
  expect((await approve(owner, c)).body.data.collection.status).toBe('approved');
  expect(await payments(owner, loan)).toHaveLength(1);
});

test('approve, reject and cancel at the same moment: one wins, loan and request agree', async () => {
  const { owner, e, loan } = await setup();
  for (let i = 0; i < 5; i += 1) {
    const before = (await payments(owner, loan)).length;
    const c = await collect(e, loan, { amount: 100 });
    const all = await Promise.all([approve(owner, c), reject(owner, c), as(e, 'post', `/staff/collections/${c.id}/cancel`)]);
    expect(all.map((r) => r.status).sort()).toEqual([200, 409, 409]);
    const { status } = (await get(e, '/staff/collections')).items[0];
    expect((await payments(owner, loan)).length - before).toBe(status === 'approved' ? 1 : 0);
  }
});

test('a failure in the middle leaves the loan and the request as they were', async () => {
  const { owner, e, loan } = await setup();
  const before = JSON.stringify(await loanOf(owner, loan));
  const c = await collect(e, loan);
  jest.spyOn(console, 'error').mockImplementation(() => {});
  const spy = jest.spyOn(Transaction, 'create').mockRejectedValue(new Error('disk full'));
  expect((await approve(owner, c)).status).toBe(500);
  spy.mockRestore();
  expect(JSON.stringify(await loanOf(owner, loan))).toBe(before);
  expect((await get(owner, '/collection-requests')).items).toHaveLength(1);
  expect((await approve(owner, c)).status).toBe(200);
  expect((await payments(owner, loan))[0].receiptNo).toBe('R-0001');
});

test('order: the earlier one first; a later payment or a closed loan says why, and it can be rejected', async () => {
  const { owner, e, loan } = await setup();
  const later = await collect(e, loan, { amount: 100 });
  const earlier = await collect(e, loan, { amount: 100, date: addDays(TODAY, -2) });
  const wait = await approve(owner, later);
  expect([wait.status, wait.body.code]).toEqual([409, 'EARLIER_COLLECTION_WAITING']);
  expect(wait.body.message).toContain('C-0002');

  await as(owner, 'post', `/loans/${loan.id}/payments`, { amount: 100, mode: 'cash', date: addDays(TODAY, -1) });
  const late = await approve(owner, earlier);
  expect([late.status, late.body.code]).toEqual([409, 'CANNOT_APPROVE']);
  expect(late.body.message).toMatch(/A payment dated .* is already saved/);
  expect((await get(owner, '/collection-requests')).items).toHaveLength(2); // still waiting
  expect((await reject(owner, earlier)).status).toBe(200);

  // The lender takes nearly everything: the waiting 100 does not fit any more.
  await as(owner, 'post', `/loans/${loan.id}/payments`, { amount: 10850, mode: 'cash' });
  const tooMuch = await approve(owner, later);
  expect(tooMuch.body.message).toBe('This collection cannot be approved. This is more than the EMIs still due (₹50.00). Penalty is paid separately. Reject this collection.');
  await as(owner, 'post', `/loans/${loan.id}/payments`, { amount: 50, mode: 'cash' });
  const { penaltyLeft } = await loanOf(owner, loan);
  if (penaltyLeft) await as(owner, 'post', `/loans/${loan.id}/payments`, { amount: penaltyLeft, mode: 'cash', purpose: 'penalty' });
  const closed = await approve(owner, later);
  expect(closed.body.message).toBe('This collection cannot be approved. This loan is already closed. Reject this collection.');
});

test('undone by the lender: the employee sees it; the loan is as before', async () => {
  const { owner, e, loan } = await setup();
  const before = await loanOf(owner, loan);
  const c = await collect(e, loan);
  await approve(owner, c);
  const [p] = await payments(owner, loan);
  expect((await as(owner, 'post', `/loans/${loan.id}/payments/${p.id}/undo`, { reason: 'Private words' })).status).toBe(200);
  const [seen] = (await get(e, '/staff/collections')).items;
  expect([seen.status, seen.reason]).toEqual(['undone', null]);
  expect((await approve(owner, c)).status).toBe(409);
  expect((await loanOf(owner, loan)).totalOutstanding).toBe(before.totalOutstanding);
  expect((await get(e, '/staff/home')).home.overview.collectedToday.count).toBe(0);
});

test('borrower moved and employee disabled meanwhile: still approved under their name; other lender: 404', async () => {
  const { owner, e, borrower, loan } = await setup();
  const c = await collect(e, loan);
  await as(owner, 'post', '/employees/assign', { borrowerIds: [borrower.id], employeeId: null });
  await as(owner, 'post', `/employees/${e.id}/disable`);
  const stranger = await registerOwner();
  expect((await approve(stranger, c)).status).toBe(404);
  expect((await reject(stranger, c)).status).toBe(404);
  expect((await get(stranger, '/collection-requests')).items).toEqual([]);
  expect((await approve(owner, c)).status).toBe(200);
  expect((await payments(owner, loan))[0].collectedBy.name).toBe('Suresh Collector');
  expect(await mongoose.connection.db.collection('collection_requests').countDocuments({ status: 'approved' })).toBe(1);
});
