/**
 * Employee panel, Feature 6: who collected how much. All rows together equal the collection
 * report of the same dates.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const FROM = addDays(TODAY, -10);
const as = (who, method, url, body) => {
  const req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  return body ? req.send(body) : req;
};
const must = async (req) => {
  const res = await req;
  if (res.status >= 300) throw new Error(`${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data;
};
const report = async (o, q = '', from = FROM, to = TODAY) =>
  (await must(as(o, 'get', `/reports/employees?from=${from}&to=${to}${q}`))).report;
const collection = async (o, from = FROM, to = TODAY) =>
  (await must(as(o, 'get', `/reports/statement?type=collection&from=${from}&to=${to}`))).statement;
const collect = async (e, loan, amount, extra = {}) =>
  (await must(as(e, 'post', `/staff/loans/${loan.id}/collections`, { amount, mode: 'cash', ...extra }))).collection;
const approve = (o, c) => must(as(o, 'post', `/collection-requests/${c.id}/approve`));
const assign = (o, b, e) => must(as(o, 'post', '/employees/assign', { borrowerIds: [b.id], employeeId: e.id }));

/** 5 weekly EMIs of 2 200, given 21 days ago. */
const giveLoan = async (owner, b) => (await must(as(owner, 'post', '/loans', {
  kind: 'emi', borrowerId: b.id, principal: 10000, givenOn: addDays(TODAY, -21),
  interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 5, frequency: 'weekly' },
  penalty: { amount: 50, graceDays: 0 },
}))).loan;

async function setup() {
  const owner = await registerOwner({ name: 'Ramesh Traders' });
  const suresh = await createEmployee(owner, { name: 'Suresh' });
  const bina = await createEmployee(owner, { name: 'Bina' });
  const [b1, b2] = [await createBorrower(owner, { name: 'First' }), await createBorrower(owner, { name: 'Second' })];
  const [l1, l2] = [await giveLoan(owner, b1), await giveLoan(owner, b2)];
  await assign(owner, b1, suresh);
  await assign(owner, b2, bina);
  return { owner, suresh, bina, b1, b2, l1, l2 };
}

test('per employee: received, by mode, waiting, rejected; the lender on their own row; equals the collection report', async () => {
  const { owner, suresh, bina, l1, l2 } = await setup();
  await approve(owner, await collect(suresh, l1, 1000.5, { date: addDays(TODAY, -2) }));
  await approve(owner, await collect(suresh, l1, 500, { mode: 'upi', date: addDays(TODAY, -1) }));
  await approve(owner, await collect(suresh, l1, 100, { purpose: 'penalty' }));
  await collect(suresh, l1, 300);
  const wrong = await collect(bina, l2, 700);
  await must(as(owner, 'post', `/collection-requests/${wrong.id}/reject`, { reason: 'Cash not received' }));
  const gone = await collect(bina, l2, 50);
  await must(as(bina, 'post', `/staff/collections/${gone.id}/cancel`));
  await must(as(owner, 'post', `/loans/${l2.id}/payments`, { amount: 2000, mode: 'bank' }));

  const r = await report(owner);
  const none = { count: 0, amount: 0 };
  expect(r).toMatchObject({ asOf: TODAY, from: FROM, to: TODAY, rows: [] });
  expect(r.people).toEqual([
    { id: suresh.id, name: 'Suresh', active: true, received: { count: 3, amount: 1600.5 },
      byMode: { cash: 1100.5, upi: 500 }, waiting: { count: 1, amount: 300 }, rejected: none },
    { id: bina.id, name: 'Bina', active: true, received: none, byMode: {}, waiting: none, rejected: { count: 1, amount: 700 } },
    { id: null, name: null, active: true, received: { count: 1, amount: 2000 }, byMode: { bank: 2000 }, waiting: none, rejected: none },
  ]);
  const { totals } = await collection(owner);
  expect(r.totals.received).toEqual({ count: totals.count, amount: totals.amount });
  expect(r.totals.byMode).toEqual(totals.byMode);
  expect([r.totals.waiting.amount, r.totals.rejected.amount]).toEqual([300, 700]);

  // Every payment behind it.
  const all = await report(owner, '&who=all');
  expect(all.rows).toHaveLength(6);
  const received = all.rows.filter((x) => x.status === 'received');
  expect(received.reduce((t, x) => t + x.amount * 100, 0)).toBe(totals.amount * 100);
  expect(all.rows[0]).toMatchObject({
    status: 'received', date: addDays(TODAY, -2), amount: 1000.5, mode: 'cash', purpose: 'kisht', receiptNo: 'C-0001',
    employeeId: suresh.id, employeeName: 'Suresh', borrower: 'First', loanNumber: l1.loanNumber,
  });
  expect(all.rows.find((x) => x.status === 'rejected')).toMatchObject({ reason: 'Cash not received', employeeName: 'Bina' });

  // One person only.
  const one = await report(owner, `&who=${suresh.id}`);
  expect([one.people.length, one.rows.length, one.totals.received.amount]).toEqual([1, 4, 1600.5]);
  const self = await report(owner, '&who=self');
  expect([self.people.map((p) => p.id), self.rows.map((x) => [x.employeeId, x.receiptNo])]).toEqual([[null], [[null, 'R-0004']]]);
});

test('by the day it was collected; an undone payment is left out', async () => {
  const { owner, suresh, l1 } = await setup();
  const old = addDays(TODAY, -8);
  await approve(owner, await collect(suresh, l1, 400, { date: old }));
  const { payment } = await approve(owner, await collect(suresh, l1, 600));
  const amount = async (from, to) => (await report(owner, '', from, to)).totals.received.amount;
  expect([await amount(old, old), await amount(TODAY, TODAY), await amount(FROM, TODAY)]).toEqual([400, 600, 1000]);
  await must(as(owner, 'post', `/loans/${l1.id}/payments/${payment.id}/undo`, { reason: 'Wrong entry' }));
  const r = await report(owner, '&who=all');
  expect([r.totals.received.amount, r.rows.length]).toEqual([400, 1]);
  expect(r.totals.received.amount).toBe((await collection(owner)).totals.amount);
});

test('moved borrower: old money stays with who collected it; a turned-off employee still shows', async () => {
  const { owner, suresh, bina, b1, l1 } = await setup();
  await approve(owner, await collect(suresh, l1, 400));
  await assign(owner, b1, bina);
  await approve(owner, await collect(bina, l1, 250));
  await must(as(owner, 'post', `/employees/${suresh.id}/disable`));
  const people = (await report(owner)).people.map((p) => [p.name, p.active, p.received.amount]);
  expect(people).toEqual([['Suresh', false, 400], ['Bina', true, 250], [null, true, 0]]);
  // Turned off and nothing in these dates: not listed.
  const before = addDays(FROM, -5);
  expect((await report(owner, '', before, before)).people.map((p) => p.name)).toEqual(['Bina', null]);
  expect((await report(owner, `&who=${suresh.id}`, before, before)).people[0].name).toBe('Suresh');
});

test('checks: dates, who, another lender, an employee', async () => {
  const { owner, suresh } = await setup();
  const status = async (who, q) => (await as(who, 'get', `/reports/employees${q}`)).status;
  expect(await status(owner, '')).toBe(400);
  expect(await status(owner, `?from=${TODAY}&to=${FROM}`)).toBe(400);
  expect(await status(owner, `?from=2024-01-01&to=2025-06-01`)).toBe(400);
  expect(await status(owner, `?from=${FROM}&to=${TODAY}&who=nobody`)).toBe(400);
  const other = await registerOwner();
  expect(await status(other, `?from=${FROM}&to=${TODAY}&who=${suresh.id}`)).toBe(404);
  expect((await report(other)).people).toHaveLength(1);
  expect(await status(suresh, `?from=${FROM}&to=${TODAY}`)).toBe(403);
});
