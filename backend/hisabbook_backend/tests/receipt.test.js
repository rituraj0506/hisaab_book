/**
 * Client requirement R5 (Step B, 7 Dec 2026): every payment gets a receipt number per lender
 * (R-0001 …, never reused) and keeps what was left right after it, so a receipt printed later
 * shows the same numbers.
 */
const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const Transaction = require('../src/modules/transactions/transaction.model');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays, dueDates } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const GIVEN = addDays(TODAY, -70); // kishte 1 and 2 late
const auth = (owner) => ({ Authorization: owner.auth });

const create = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const pay = (owner, id, body, key) => {
  const req = api().post(`/api/v1/loans/${id}/payments`).set(auth(owner));
  if (key) req.set('Idempotency-Key', key);
  return req.send({ mode: 'cash', ...body });
};
const history = async (owner, id) =>
  (await api().get(`/api/v1/loans/${id}/transactions`).set(auth(owner))).body.data.items;
const loanA = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 100000,
  givenOn: GIVEN,
  interest: { mode: 'rate', ratePercent: 18, ratePer: 'loan' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});

async function setup() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name: 'Sandeep' });
  return { owner, borrower };
}

describe('receipt numbers', () => {
  test('R-0001, R-0002 … across all loans of the lender; shown in history', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id));
    const b = await create(owner, loanA(borrower.id));
    const p1 = (await pay(owner, a.id, { amount: 1000 })).body.data.payment;
    const p2 = (await pay(owner, b.id, { amount: 2000 })).body.data.payment;
    const p3 = (await pay(owner, a.id, { amount: 3000 })).body.data.payment;
    expect([p1.receiptNo, p2.receiptNo, p3.receiptNo]).toEqual(['R-0001', 'R-0002', 'R-0003']);
    const items = await history(owner, a.id);
    expect(items.filter((i) => i.type === 'payment').map((i) => i.receiptNo)).toEqual(['R-0003', 'R-0001']);
    expect(items.find((i) => i.type === 'disbursal').receiptNo).toBeNull();
  });

  test('same Idempotency-Key again: the same payment and the same receipt number', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id));
    const first = await pay(owner, a.id, { amount: 1000 }, 'receipt-key-1');
    const again = await pay(owner, a.id, { amount: 1000 }, 'receipt-key-1');
    expect(again.status).toBe(200);
    expect(again.body.data.payment.receiptNo).toBe(first.body.data.payment.receiptNo);
    const next = await pay(owner, a.id, { amount: 1000 });
    expect(next.body.data.payment.receiptNo).toBe('R-0002');
  });

  test('a refused payment does not use a number', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id));
    expect((await pay(owner, a.id, { amount: 999999 })).status).toBe(400);
    expect((await pay(owner, a.id, { amount: 1, purpose: 'penalty' })).status).toBe(400);
    expect((await pay(owner, a.id, { amount: 1000 })).body.data.payment.receiptNo).toBe('R-0001');
  });

  test('undone payment keeps its number; the number is never given again', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id));
    const p = (await pay(owner, a.id, { amount: 1000 })).body.data.payment;
    await api().post(`/api/v1/loans/${a.id}/payments/${p.id}/undo`).set(auth(owner)).send({ reason: 'Wrong amount' });
    const next = (await pay(owner, a.id, { amount: 1000 })).body.data.payment;
    expect(next.receiptNo).toBe('R-0002');
    const undone = (await history(owner, a.id)).find((i) => i.id === p.id);
    expect(undone).toMatchObject({ receiptNo: 'R-0001', reversed: true });
  });

  test('each lender has their own R-0001', async () => {
    const one = await setup();
    const two = await setup();
    const a = await create(one.owner, loanA(one.borrower.id));
    const b = await create(two.owner, loanA(two.borrower.id));
    expect((await pay(one.owner, a.id, { amount: 100 })).body.data.payment.receiptNo).toBe('R-0001');
    expect((await pay(two.owner, b.id, { amount: 100 })).body.data.payment.receiptNo).toBe('R-0001');
  });

  test('payments at the same moment on different loans get different numbers', async () => {
    const { owner, borrower } = await setup();
    const loans = [];
    for (let i = 0; i < 4; i += 1) loans.push(await create(owner, loanA(borrower.id)));
    const res = await Promise.all(loans.map((l) => pay(owner, l.id, { amount: 500 })));
    const numbers = res.map((r) => r.body.data.payment.receiptNo).sort();
    expect(numbers).toEqual(['R-0001', 'R-0002', 'R-0003', 'R-0004']);
  });
});

describe('balance after the payment (for the receipt)', () => {
  test('kisht payment: kishte left, penalty apart, next due', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id, { penalty: { amount: 500, graceDays: 0 } }));
    const due = dueDates({ frequency: 'monthly', count: 12, givenOn: GIVEN });
    const p = (await pay(owner, a.id, { amount: 9833.33 })).body.data.payment;
    expect(p.balanceAfter).toEqual({
      kishteLeft: 108166.67,
      penaltyLeft: 1000,
      charges: 0,
      total: 109166.67,
      closed: false,
      late: { amount: 9833.33, count: 1 }, // kisht 2 is still late
      nextDue: { dueOn: due[2], amount: 9833.33 }, // the next one not yet late
    });
  });

  test('penalty payment: penalty left goes down; kishte unchanged', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id, { penalty: { amount: 500, graceDays: 0 } }));
    const p = (await pay(owner, a.id, { amount: 300, purpose: 'penalty' })).body.data.payment;
    expect(p.balanceAfter).toMatchObject({ kishteLeft: 118000, penaltyLeft: 700, total: 118700, closed: false });
  });

  test('settle: the receipt says the loan is closed', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id));
    const s = (await api().post(`/api/v1/loans/${a.id}/settle`).set(auth(owner))
      .send({ mode: 'upi', discount: 5000 })).body.data.payment;
    expect(s).toMatchObject({ receiptNo: 'R-0001', purpose: 'settle' });
    expect(s.balanceAfter).toMatchObject({ total: 0, closed: true, nextDue: null });
    expect(s.allocation.discount).toBe(5000);
  });

  test('history keeps the balance as it was then (a later payment does not change it)', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id));
    await pay(owner, a.id, { amount: 1000 });
    await pay(owner, a.id, { amount: 2000 });
    const items = (await history(owner, a.id)).filter((i) => i.type === 'payment');
    expect(items.map((i) => i.balanceAfter.total)).toEqual([115000, 117000]);
  });

  test('a payment saved before receipts existed: no number, no balance (app hides those lines)', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id));
    await Transaction.create({
      ownerId: new mongoose.Types.ObjectId(String(owner.user.id)),
      loanId: a.id,
      borrowerId: borrower.id,
      type: 'payment',
      date: new Date(`${TODAY}T00:00:00Z`),
      amountPaise: 100,
      mode: 'cash',
      allocation: { interestPaise: 100 },
    });
    const old = (await history(owner, a.id)).find((i) => i.type === 'payment');
    expect(old).toMatchObject({ receiptNo: null, balanceAfter: null, purpose: 'kisht' });
  });
});

// Module 8 (receipt) — more checks.
describe('receipt numbers past 9999 and the balance printed', () => {
  test('after R-9999 comes R-10000, then R-10001 (no wrap, no clash)', async () => {
    const ReceiptCounter = require('../src/modules/payments/receipt_counter.model');
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id));
    await pay(owner, loan.id, { amount: 1 }); // R-0001, makes the counter
    await ReceiptCounter.updateMany({}, { $set: { seq: 9999 } });
    const a = await pay(owner, loan.id, { amount: 1 });
    const b = await pay(owner, loan.id, { amount: 1 });
    expect(a.body.data.payment.receiptNo).toBe('R-10000');
    expect(b.body.data.payment.receiptNo).toBe('R-10001');
  });

  test('every payment of a lender has its own number, also with undos in between', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id));
    const ids = [];
    for (let i = 0; i < 6; i += 1) {
      const res = await pay(owner, loan.id, { amount: 10 });
      ids.push(res.body.data.payment.id);
      if (i % 2 === 1) {
        await api().post(`/api/v1/loans/${loan.id}/payments/${ids.pop()}/undo`).set(auth(owner)).send({ reason: 'Typed twice' });
      }
    }
    const numbers = (await Transaction.find({ type: 'payment' }).lean()).map((t) => t.receiptNo);
    expect(new Set(numbers).size).toBe(6);
    expect(numbers.sort()).toEqual(['R-0001', 'R-0002', 'R-0003', 'R-0004', 'R-0005', 'R-0006']);
  });

  test('the balance on the receipt matches the loan right after the payment', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, { penalty: { amount: 300, graceDays: 0 } }));
    const res = await pay(owner, loan.id, { amount: 5000 });
    const after = (await api().get(`/api/v1/loans/${loan.id}`).set(auth(owner))).body.data.loan;
    expect(res.body.data.payment.balanceAfter).toMatchObject({
      kishteLeft: after.kishteLeft,
      penaltyLeft: after.penaltyLeft,
      total: after.totalOutstanding,
      closed: false,
    });
  });
});
