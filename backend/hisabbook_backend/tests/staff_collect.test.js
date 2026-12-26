/**
 * Employee panel, Feature 4: an employee collects. A receipt C-0001 is made and the request waits;
 * the loan, dashboard and reports do not move, and nothing private comes back (errors included).
 */
const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const as = (who, method, url, body, key) => {
  let req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  if (key) req = req.set('Idempotency-Key', key);
  return body ? req.send(body) : req;
};
const collect = (who, loanId, body = {}, key) =>
  as(who, 'post', `/staff/loans/${loanId}/collections`, { amount: 2200, mode: 'cash', ...body }, key);
const list = async (who, q = '') => (await as(who, 'get', `/staff/collections${q}`)).body.data;
const count = () => mongoose.connection.db.collection('collection_requests').countDocuments();

/** 5 weekly EMIs of 2 200, given 21 days ago: 2 late, 1 today, penalty 100. */
const terms = (borrowerId) => ({
  kind: 'emi', borrowerId, principal: 10000, givenOn: addDays(TODAY, -21),
  interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 5, frequency: 'weekly' },
  penalty: { amount: 50, graceDays: 0 },
});

async function setup() {
  const owner = await registerOwner({ name: 'Ramesh Traders' });
  const e = await createEmployee(owner, { name: 'Suresh Collector' });
  const borrower = await createBorrower(owner, { name: 'Late Person' });
  const loan = (await as(owner, 'post', '/loans', terms(borrower.id))).body.data.loan;
  await as(owner, 'post', '/employees/assign', { borrowerIds: [borrower.id], employeeId: e.id });
  return { owner, e, borrower, loan };
}

test('collect: receipt C-0001, waiting; the lender sees no change anywhere', async () => {
  const { owner, e, borrower, loan } = await setup();
  const urls = [
    `/loans/${loan.id}`, `/loans/${loan.id}/transactions`, '/dashboard', '/dashboard/summary', '/collections',
    '/reports/kamai', '/reports/par', '/reports/monthly', `/reports/statement?type=collection&from=${TODAY}&to=${TODAY}`,
  ];
  const read = async () => {
    const out = {};
    for (const u of urls) {
      const res = await as(owner, 'get', u);
      expect([u, res.status]).toEqual([u, 200]);
      out[u] = res.body.data;
    }
    // The only thing that changes is the count of what waits (Feature 5).
    return JSON.stringify(out).replace(/"collectionsWaiting":\{[^}]+\}/g, '');
  };
  const before = await read();
  const res = await collect(e, loan.id, { amount: 2200.5, mode: 'upi', note: 'UPI 55', date: addDays(TODAY, -1) });
  expect(res.status).toBe(201);
  expect(res.body.data.collection).toEqual({
    id: expect.any(String), receiptNo: 'C-0001', status: 'pending', amount: 2200.5, date: addDays(TODAY, -1),
    mode: 'upi', purpose: 'kisht', note: 'UPI 55', reason: null, createdAt: expect.any(String),
    employeeId: e.id, employeeName: 'Suresh Collector', borrower: { id: borrower.id, name: 'Late Person', mobile: borrower.mobile },
    loan: { id: loan.id, loanNumber: loan.loanNumber, kind: 'emi' }, lender: { name: 'Ramesh Traders', mobile: owner.user.mobile },
  });
  expect(await read()).toBe(before);

  await collect(e, loan.id, { amount: 100, purpose: 'penalty' });
  const { home } = (await as(e, 'get', '/staff/home')).body.data;
  expect(home.waiting).toEqual({ count: 2, amount: 2300.5 });
  expect(home.overview.collectedToday).toEqual({ count: 1, amount: 100 });
  const seen = (await as(e, 'get', `/staff/borrowers/${borrower.id}`)).body.data.borrower.loans[0];
  expect(seen).toMatchObject({ waiting: 2300.5, late: { amount: 4400 } });
  expect((await list(e)).items.map((i) => i.receiptNo)).toEqual(['C-0002', 'C-0001']);
});

test('too much, counting what waits: refused without saying how much is left; no number used', async () => {
  const { e, loan } = await setup();
  const over = await collect(e, loan.id, { amount: 11000.01 });
  expect(over.status).toBe(400);
  expect(over.body.message).toBe('This is more than what is left to pay on this loan. Check the amount.');
  const penalty = await collect(e, loan.id, { amount: 101, purpose: 'penalty' });
  expect([penalty.status, penalty.body.message]).toEqual([400, 'This is more than the penalty due. Check the amount.']);
  expect(JSON.stringify([over.body, penalty.body])).not.toMatch(/\d{3,}\.\d\d|11000|₹|interest|principal/i);
  const exact = await collect(e, loan.id, { amount: 11000 }); // an advance, nothing waiting
  expect([exact.status, exact.body.data.collection.receiptNo]).toEqual([201, 'C-0001']);
});

test('the same due is not collected twice: refused while the first one waits, free again after', async () => {
  const { owner, e, borrower, loan } = await setup(); // 6 600 due now, 100 penalty
  const first = (await collect(e, loan.id, { amount: 6600 })).body.data.collection;
  for (const amount of [6600, 1]) {
    const again = await collect(e, loan.id, { amount });
    expect([again.status, again.body.code]).toEqual([409, 'ALREADY_COLLECTED']);
    expect(again.body.message).toMatch(/^₹6,600 is already collected on this loan and waiting/);
  }
  // The penalty is its own due, and is not taken twice either.
  expect((await collect(e, loan.id, { amount: 100, purpose: 'penalty' })).status).toBe(201);
  expect((await collect(e, loan.id, { amount: 100, purpose: 'penalty' })).status).toBe(400);
  const seen = (await as(e, 'get', `/staff/borrowers/${borrower.id}`)).body.data.borrower;
  expect(seen.loans[0]).toMatchObject({ waiting: 6700, waitingPenalty: 100 });
  expect((await as(e, 'get', '/staff/borrowers?view=all')).body.data.items[0].waiting).toBe(6700);
  expect(await count()).toBe(2);

  // Rejected: the due can be collected, also in parts, but never above it.
  await as(owner, 'post', `/collection-requests/${first.id}/reject`, { reason: 'Cash not received' });
  const part = (await collect(e, loan.id, { amount: 6000 })).body.data.collection;
  expect((await collect(e, loan.id, { amount: 600.01 })).status).toBe(409);
  const rest = (await collect(e, loan.id, { amount: 600 })).body.data.collection;
  // Approved: the next EMI can be taken early.
  for (const c of [part, rest]) {
    expect((await as(owner, 'post', `/collection-requests/${c.id}/approve`)).status).toBe(200);
  }
  expect((await collect(e, loan.id, { amount: 2200 })).status).toBe(201);
  expect((await collect(e, loan.id, { amount: 2200 })).status).toBe(409);
});

test('an EMI with paise: less, the rest later, and more than the EMI', async () => {
  const start = async () => {
    const owner = await registerOwner({ name: 'Ramesh Traders' });
    const e = await createEmployee(owner, { name: 'Suresh Collector' });
    const borrower = await createBorrower(owner, { name: 'Paise Person' });
    // 64 000 in 12 weekly EMIs; the first is due today.
    const made = await as(owner, 'post', '/loans', {
      ...terms(borrower.id), principal: 50000, givenOn: addDays(TODAY, -7),
      interest: { mode: 'rate', ratePercent: 28, ratePer: 'loan' }, emi: { count: 12, frequency: 'weekly' },
    });
    await as(owner, 'post', '/employees/assign', { borrowerIds: [borrower.id], employeeId: e.id });
    const id = made.body.data.loan.id;
    const due = async () => {
      const l = (await as(e, 'get', `/staff/borrowers/${borrower.id}`)).body.data.borrower.loans[0];
      return { today: l.dueToday, late: l.late.amount, next: l.nextDue?.amount };
    };
    const take = async (amount) => {
      const c = await collect(e, id, { amount });
      expect(c.status).toBe(201);
      expect((await as(owner, 'post', `/collection-requests/${c.body.data.collection.id}/approve`)).status).toBe(200);
    };
    return { e, id, due, take };
  };

  const less = await start();
  expect(await less.due()).toEqual({ today: 5333.33, late: 0, next: 5333.33 });
  await less.take(2300);
  expect(await less.due()).toEqual({ today: 3033.33, late: 0, next: 3033.33 });
  // The rest in two parts, both waiting: up to the last paisa, not one more.
  expect((await collect(less.e, less.id, { amount: 1000.5 })).status).toBe(201);
  expect((await collect(less.e, less.id, { amount: 2032.84 })).status).toBe(409);
  expect((await collect(less.e, less.id, { amount: 2032.83 })).status).toBe(201);

  // More: this EMI is paid, the rest goes into the next one.
  const more = await start();
  await more.take(10000);
  expect(await more.due()).toEqual({ today: 0, late: 0, next: 666.66 });
});

test('double tap and weak network: one collection; the same key for another amount is refused', async () => {
  const { e, loan } = await setup();
  const key = 'collect-key-1';
  const both = await Promise.all([collect(e, loan.id, {}, key), collect(e, loan.id, {}, key)]);
  expect(both.map((r) => r.status).sort()).toEqual([200, 201]);
  expect(new Set(both.map((r) => r.body.data.collection.id)).size).toBe(1);
  expect(await count()).toBe(1);
  const other = await collect(e, loan.id, { amount: 500 }, key);
  expect([other.status, other.body.code]).toEqual([409, 'COLLECTION_ALREADY_SAVED']);
});

test('at the same moment: together never more than is due', async () => {
  const { e, loan } = await setup();
  const all = await Promise.all([1, 2, 3].map(() => collect(e, loan.id, { amount: 5000 })));
  expect(all.map((r) => r.status).sort()).toEqual([201, 409, 409]);
  expect((await list(e)).items.map((i) => i.receiptNo)).toEqual(['C-0001']);
});

test('refused: future or too early date, bad amount, closed loan, not assigned, switched off', async () => {
  const { owner, e, borrower, loan } = await setup();
  for (const body of [{ date: addDays(TODAY, 1) }, { date: addDays(TODAY, -30) }, { amount: 0 }, { amount: 1.234 }, { mode: 'card' }, { purpose: 'settle' }]) {
    expect([body, (await collect(e, loan.id, body)).status]).toEqual([body, 400]);
  }
  await as(owner, 'patch', `/employees/${e.id}`, { permissions: { collectPayment: false } });
  const off = await collect(e, loan.id);
  expect([off.status, off.body.code]).toEqual([403, 'FEATURE_OFF']);
  await as(owner, 'patch', `/employees/${e.id}`, { permissions: { collectPayment: true } });

  await as(owner, 'post', '/employees/assign', { borrowerIds: [borrower.id], employeeId: null }); // moved in between
  expect((await collect(e, loan.id)).status).toBe(404);
  await as(owner, 'post', '/employees/assign', { borrowerIds: [borrower.id], employeeId: e.id });
  const b = await registerOwner();
  const theirs = (await as(b, 'post', '/loans', terms((await createBorrower(b)).id))).body.data.loan;
  expect((await collect(e, theirs.id)).status).toBe(404);

  await as(owner, 'post', `/loans/${loan.id}/settle`, { mode: 'cash' });
  const closed = await collect(e, loan.id);
  expect([closed.status, closed.body.code]).toEqual([409, 'LOAN_CLOSED']);
  expect(await count()).toBe(0);
});

test('while one waits the loan cannot be settled, cancelled or corrected; a payment still can be taken', async () => {
  const { owner, e, borrower, loan } = await setup();
  const { collection } = (await collect(e, loan.id)).body.data;
  const tries = [
    () => as(owner, 'post', `/loans/${loan.id}/settle`, { mode: 'cash' }),
    () => as(owner, 'post', `/loans/${loan.id}/cancel`, { reason: 'Wrong loan' }),
    () => as(owner, 'put', `/loans/${loan.id}`, { ...terms(borrower.id), principal: 12000 }),
  ];
  for (const t of tries) {
    const res = await t();
    expect([res.status, res.body.code]).toEqual([409, 'COLLECTION_WAITING']);
    expect(res.body.message).toMatch(/₹2,200 collected by Suresh Collector \(C-0001\)/);
  }
  await as(e, 'post', `/staff/collections/${collection.id}/cancel`);
  expect((await tries[2]()).status).toBe(200);
  await collect(e, loan.id);
  expect((await as(owner, 'post', `/loans/${loan.id}/payments`, { amount: 100, mode: 'cash' })).status).toBe(201);
});

test('cancel: only own, only while waiting; the number is not used again', async () => {
  const { owner, e, borrower, loan } = await setup();
  const { collection } = (await collect(e, loan.id)).body.data;
  const other = await createEmployee(owner, { name: 'Other Employee' });
  const url = `/staff/collections/${collection.id}/cancel`;
  expect((await as(other, 'post', url)).status).toBe(404);
  expect((await list(other)).items).toEqual([]);
  // Moved to somebody else and switched off: still their own to see and cancel.
  await as(owner, 'post', '/employees/assign', { borrowerIds: [borrower.id], employeeId: other.id });
  await as(owner, 'patch', `/employees/${e.id}`, { permissions: { collectPayment: false } });
  const res = await as(e, 'post', url);
  expect([res.status, res.body.data.collection.status]).toEqual([200, 'cancelled']);
  const again = await as(e, 'post', url);
  expect([again.status, again.body.code]).toEqual([409, 'COLLECTION_DECIDED']);
  expect((await collect(other, loan.id)).body.data.collection.receiptNo).toBe('C-0002');
  expect((await list(e, '?status=pending')).items).toEqual([]);
  expect((await list(e, '?status=cancelled')).items).toHaveLength(1);
  expect((await as(e, 'get', '/staff/home')).body.data.home.waiting.count).toBe(0);
});

test('a long list comes in pages', async () => {
  const { e, loan } = await setup();
  await collect(e, loan.id, { amount: 1 });
  const c = mongoose.connection.db.collection('collection_requests');
  const { _id, ...one } = await c.findOne({});
  await c.insertMany(Array.from({ length: 50 }, (_, i) => ({ ...one, receiptNo: `X-${i}` })));
  const first = await list(e);
  expect(first.items).toHaveLength(50);
  const second = await list(e, `?before=${first.next}`);
  expect([second.items.map((i) => i.id), second.next]).toEqual([[String(_id)], null]);
});
