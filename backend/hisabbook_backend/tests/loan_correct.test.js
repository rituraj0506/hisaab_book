/**
 * PUT /loans/:loanId — correct a loan entered with a mistake, only while nothing but the money
 * given is on it (owner, 18 Dec 2026; tracker LOAN_CORRECTION_TRACKER.md).
 */
const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const GIVEN = '2026-12-16';

/** ₹10,000 at 5% a month, 12 monthly EMIs (EMI 1,333.33). */
const body = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 10000,
  givenOn: GIVEN,
  interest: { mode: 'rate', method: 'flat', ratePercent: 5, ratePer: 'month' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});

async function setup(extra = {}) {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name: 'Ram' });
  const res = await api().post('/api/v1/loans').set('Authorization', owner.auth).send(body(borrower.id, extra));
  expect(res.status).toBe(201);
  return { owner, borrower, loan: res.body.data.loan };
}

const correct = (owner, id, data) => api().put(`/api/v1/loans/${id}`).set('Authorization', owner.auth).send(data);
const disbursal = (id) =>
  mongoose.connection.db.collection('transactions').findOne({ loanId: new mongoose.Types.ObjectId(id), type: 'disbursal' });

test('a typo is fixed in place: same loan and number, new schedule, ledger and history follow', async () => {
  const { owner, borrower, loan } = await setup();
  const before = await mongoose.connection.db.collection('loans').findOne({ _id: new mongoose.Types.ObjectId(loan.id) });

  const res = await correct(owner, loan.id, body(borrower.id, { principal: 12000, givenOn: '2026-12-10' }));
  expect(res.status).toBe(200);
  const l = res.body.data.loan;
  expect(l.id).toBe(loan.id);
  expect(l.loanNumber).toBe(loan.loanNumber);
  expect(l.principal).toBe(12000);
  expect(l.givenOn).toBe('2026-12-10');
  expect(l.installmentAmount).toBe(1600); // (12,000 + 7,200) / 12
  expect(l.firstDueOn).toBe('2027-01-10');

  const changes = l.assetHistory[0].changes;
  expect(changes).toEqual(expect.arrayContaining([
    { field: 'principal', from: '₹10,000', to: '₹12,000' },
    { field: 'givenOn', from: GIVEN, to: '2026-12-10' },
    { field: 'emis', from: '₹1,333.33 × 12 monthly', to: '₹1,600 × 12 monthly' },
    { field: 'firstDueOn', from: '2027-01-16', to: '2027-01-10' },
  ]));

  const t = await disbursal(loan.id);
  expect(t.amountPaise).toBe(1200000);
  expect(t.date.toISOString().slice(0, 10)).toBe('2026-12-10');

  const after = await mongoose.connection.db.collection('loans').findOne({ _id: before._id });
  expect(after.createdAt).toEqual(before.createdAt);
  expect(after.updatedAt.getTime()).toBeGreaterThanOrEqual(before.updatedAt.getTime());

  // The list and the lent report see the corrected loan only once.
  const list = await api().get('/api/v1/loans').set('Authorization', owner.auth);
  expect(list.body.data.items.map((x) => [x.id, x.principal])).toEqual([[loan.id, 12000]]);
  const lent = await api().get('/api/v1/reports/statement?type=lent&from=2026-12-01&to=2026-12-31').set('Authorization', owner.auth);
  expect(lent.body.data.statement.totals).toMatchObject({ count: 1, principal: 12000 });
});

test('things left out of the correction are removed: dealer, grace, charges, purpose', async () => {
  const { owner, borrower, loan } = await setup({
    assignedTo: 'Sharma Motors',
    purpose: 'battery',
    charges: [{ name: 'File charge', amount: 200 }],
    emi: { count: 12, frequency: 'monthly', firstDueOn: '2027-01-26', firstDueGrace: true },
  });
  expect(loan.firstDueGraceDays).toBe(10);

  const res = await correct(owner, loan.id, body(borrower.id));
  const l = res.body.data.loan;
  expect(l.assignedTo).toBeNull();
  expect(l.purpose).toBeNull();
  expect(l.charges).toEqual([]);
  expect(l.payout).toBe(10000);
  expect(l.firstDueGraceDays).toBe(0);
  expect(l.firstDueOn).toBe('2027-01-16');
  const fields = l.assetHistory[0].changes.map((c) => c.field);
  expect(fields).toEqual(expect.arrayContaining(['assignedTo', 'purpose', 'charges', 'payout', 'firstDueGraceDays']));
});

test('a loan with a payment, even an undone one, cannot be corrected', async () => {
  const { owner, borrower, loan } = await setup();
  const paid = await api().post(`/api/v1/loans/${loan.id}/payments`).set('Authorization', owner.auth).send({ amount: 500, mode: 'cash' });
  let res = await correct(owner, loan.id, body(borrower.id, { principal: 12000 }));
  expect(res.status).toBe(409);
  expect(res.body.code).toBe('LOAN_HAS_ACTIVITY');

  await api().post(`/api/v1/loans/${loan.id}/payments/${paid.body.data.payment.id}/undo`)
    .set('Authorization', owner.auth).send({ reason: 'Typed wrong' });
  res = await correct(owner, loan.id, body(borrower.id, { principal: 12000 }));
  expect(res.status).toBe(409);
  const got = await api().get(`/api/v1/loans/${loan.id}`).set('Authorization', owner.auth);
  expect(got.body.data.loan.principal).toBe(10000);
});

test('a penalty added by hand also stops a correction', async () => {
  const { owner, borrower, loan } = await setup();
  const pen = await api().post(`/api/v1/loans/${loan.id}/penalties`).set('Authorization', owner.auth)
    .send({ action: 'add', amount: 100, kishtNo: 1, reason: 'Came late' });
  expect(pen.status).toBeLessThan(300);
  const res = await correct(owner, loan.id, body(borrower.id, { principal: 12000 }));
  expect(res.status).toBe(409);
  expect(res.body.code).toBe('LOAN_HAS_ACTIVITY');
});

test('a cancelled loan cannot be corrected', async () => {
  const { owner, borrower, loan } = await setup();
  await api().post(`/api/v1/loans/${loan.id}/cancel`).set('Authorization', owner.auth).send({ reason: 'Wrong loan' });
  const res = await correct(owner, loan.id, body(borrower.id));
  expect(res.status).toBe(409);
  expect(res.body.code).toBe('LOAN_NOT_ACTIVE');
});

test('the borrower cannot be changed', async () => {
  const { owner, loan } = await setup();
  const other = await createBorrower(owner, { name: 'Shyam' });
  const res = await correct(owner, loan.id, body(other.id));
  expect(res.status).toBe(400);
});

test('loan number: a free one can be typed, a used one is refused', async () => {
  const { owner, borrower, loan } = await setup();
  const second = await api().post('/api/v1/loans').set('Authorization', owner.auth).send(body(borrower.id));
  const taken = second.body.data.loan.loanNumber;

  const bad = await correct(owner, loan.id, body(borrower.id, { loanNumber: taken }));
  expect(bad.status).toBe(409);
  expect(bad.body.code).toBe('LOAN_NUMBER_TAKEN');

  const ok = await correct(owner, loan.id, body(borrower.id, { loanNumber: 'RAM-1' }));
  expect(ok.status).toBe(200);
  expect(ok.body.data.loan.loanNumber).toBe('RAM-1');
  // Its own number is not "taken".
  expect((await correct(owner, loan.id, body(borrower.id, { loanNumber: 'RAM-1', principal: 11000 }))).status).toBe(200);
});

test('the same correction sent twice changes nothing the second time', async () => {
  const { owner, borrower, loan } = await setup();
  await correct(owner, loan.id, body(borrower.id, { principal: 12000 }));
  const again = await correct(owner, loan.id, body(borrower.id, { principal: 12000 }));
  expect(again.status).toBe(200);
  expect(again.body.data.loan.assetHistory).toHaveLength(1);
});

test('a wrong form is refused and the loan stays as it was', async () => {
  const { owner, borrower, loan } = await setup();
  const res = await correct(owner, loan.id, body(borrower.id, { principal: 0 }));
  expect(res.status).toBe(400);
  const got = await api().get(`/api/v1/loans/${loan.id}`).set('Authorization', owner.auth);
  expect(got.body.data.loan.principal).toBe(10000);
});

test('after a correction, payments go by the new schedule', async () => {
  const { owner, borrower, loan } = await setup();
  await correct(owner, loan.id, body(borrower.id, { principal: 12000 }));
  const paid = await api().post(`/api/v1/loans/${loan.id}/payments`).set('Authorization', owner.auth).send({ amount: 1600, mode: 'cash' });
  expect(paid.status).toBe(201);
  expect(paid.body.data.loan.paidCount).toBe(1);
  // Now money has touched it: no more corrections.
  expect((await correct(owner, loan.id, body(borrower.id))).status).toBe(409);
});

test('another lender cannot correct the loan (404)', async () => {
  const { borrower, loan } = await setup();
  const other = await registerOwner({ name: 'Other' });
  const res = await correct(other, loan.id, body(borrower.id));
  expect(res.status).toBe(404);
});
