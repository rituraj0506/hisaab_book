/**
 * Step 4 — collecting payments: preview, collect, ledger, undo; EMI, one-time and byaj.
 * Dates are relative to today (India) so the tests never go stale.
 */
const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays, dueDates, byajAccruedPaise } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const GIVEN = addDays(TODAY, -70); // two monthly kishte already late

async function setup() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name: 'Sandeep' });
  return { owner, borrower };
}

async function createLoan(owner, body) {
  const res = await api().post('/api/v1/loans').set('Authorization', owner.auth).send(body);
  if (res.status !== 201) throw new Error(`loan failed ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
}

/** Loan A: ₹1,00,000, 18% on the loan, 12 monthly kishte of 9,833.33. */
const loanA = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 100000,
  givenOn: GIVEN,
  interest: { mode: 'rate', ratePercent: 18, ratePer: 'loan' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});

const pay = (owner, loanId, body, key) => {
  const req = api().post(`/api/v1/loans/${loanId}/payments`).set('Authorization', owner.auth);
  if (key) req.set('Idempotency-Key', key);
  return req.send({ mode: 'cash', ...body });
};
const preview = (owner, loanId, body) =>
  api().post(`/api/v1/loans/${loanId}/payments/preview`).set('Authorization', owner.auth).send(body);
const ledger = (owner, loanId) =>
  api().get(`/api/v1/loans/${loanId}/transactions`).set('Authorization', owner.auth);
const undo = (owner, loanId, paymentId, reason = 'Entered twice by mistake') =>
  api()
    .post(`/api/v1/loans/${loanId}/payments/${paymentId}/undo`)
    .set('Authorization', owner.auth)
    .send({ reason });
const getLoan = async (owner, id) =>
  (await api().get(`/api/v1/loans/${id}`).set('Authorization', owner.auth)).body.data.loan;

// ---------------------------------------------------------------------------
describe('EMI loan payments', () => {
  test('preview shows the split and saves nothing', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await preview(owner, loan.id, { amount: 5000 });

    expect(res.status).toBe(200);
    expect(res.body.data.preview).toMatchObject({
      amount: 5000,
      date: TODAY,
      allocation: {
        charges: 0, penalty: 0, interest: 1500, principal: 3500,
        kishte: [{ no: 1, penalty: 0, interest: 1500, principal: 3500 }],
      },
      closesLoan: false,
      dueBefore: 118000,
      dueAfter: 113000,
    });
    expect((await getLoan(owner, loan.id)).totalOutstanding).toBe(118000);
  });

  test('₹5,000 cash: kisht 1 part paid (still late), loan and ledger updated', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await pay(owner, loan.id, { amount: 5000, note: 'Shop visit' });

    expect(res.status).toBe(201);
    expect(res.body.data.payment).toMatchObject({
      type: 'payment', amount: 5000, mode: 'cash', note: 'Shop visit', date: TODAY, canUndo: true,
    });
    const l = res.body.data.loan;
    expect(l).toMatchObject({
      totalOutstanding: 113000,
      paidTotal: 5000,
      percentRepaid: 4,
      overdueCount: 2,
      overdueAmount: 14666.66,
      lastPaymentOn: TODAY,
      principalOutstanding: 96500,
    });
    expect(l.installments[0]).toMatchObject({ paid: 5000, due: 4833.33, status: 'overdue' });
  });

  test('paying both late kishte clears the late banner', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const l = (await pay(owner, loan.id, { amount: 19666.66 })).body.data.loan;
    expect(l).toMatchObject({ overdueCount: 0, overdueAmount: 0, daysOverdue: 0, paidCount: 2 });
    expect(l.nextDue.no).toBe(3);
  });

  test('advance goes to the next kishte', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const l = (await pay(owner, loan.id, { amount: 25000 })).body.data.loan;
    expect(l.installments.slice(0, 3).map((k) => k.status)).toEqual(['paid', 'paid', 'upcoming']);
    expect(l.installments[2]).toMatchObject({ paid: 5333.34, due: 4499.99 });
    expect(l.nextDue).toMatchObject({ no: 3, amount: 4499.99 });
  });

  test('paying everything closes the loan; then no more payments', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const l = (await pay(owner, loan.id, { amount: 118000, mode: 'upi' })).body.data.loan;
    expect(l).toMatchObject({ status: 'closed', closedAt: TODAY, totalOutstanding: 0, percentRepaid: 100 });
    expect(l.installments.every((k) => k.status === 'paid')).toBe(true);

    const again = await pay(owner, loan.id, { amount: 1 });
    expect(again.status).toBe(409);
    expect(again.body.code).toBe('LOAN_CLOSED');

    const counts = await api().get('/api/v1/loans/counts').set('Authorization', owner.auth);
    expect(counts.body.data.counts).toEqual({ active: 0, closed: 1, cancelled: 0 });
    const b = await api().get(`/api/v1/borrowers/${borrower.id}`).set('Authorization', owner.auth);
    expect(b.body.data.borrower.loans).toEqual({ activeCount: 0, totalOutstanding: 0 });
  });

  test('more than what is due is refused, nothing saved', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await pay(owner, loan.id, { amount: 118000.01 });
    expect(res.status).toBe(400);
    expect(res.body.message).toContain('more than the kishte still due (₹118000.00)');
    expect((await getLoan(owner, loan.id)).totalOutstanding).toBe(118000);
  });

  test('a charge to collect later is taken first (P13)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id, {
      charges: [{ name: 'Processing fee', amount: 2500 }], chargesCollection: 'separate',
    }));
    const res = await pay(owner, loan.id, { amount: 3000 });
    expect(res.body.data.payment.allocation).toMatchObject({ charges: 2500, interest: 500, principal: 0 });
    expect(res.body.data.loan.pendingCharges).toBe(0);
  });

  test.each([
    ['zero', { amount: 0 }, 'body.amount'],
    ['negative', { amount: -5 }, 'body.amount'],
    ['3 decimals', { amount: 10.005 }, 'body.amount'],
    ['future date', { amount: 10, date: addDays(TODAY, 1) }, 'body.date'],
    ['not a date', { amount: 10, date: '2026-02-30' }, 'body.date'],
    ['unknown mode', { amount: 10, mode: 'cheque' }, 'body.mode'],
    ['note too long', { amount: 10, note: 'x'.repeat(201) }, 'body.note'],
  ])('400 for %s', async (_n, body, field) => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await pay(owner, loan.id, body);
    expect(res.status).toBe(400);
    expect(res.body.errors.map((e) => e.field)).toContain(field);
  });

  test('mode is required', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await api().post(`/api/v1/loans/${loan.id}/payments`).set('Authorization', owner.auth)
      .send({ amount: 10 });
    expect(res.status).toBe(400);
    expect(res.body.errors.map((e) => e.field)).toContain('body.mode');
  });

  test('date before the loan date, or before the last payment → 400', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const early = await pay(owner, loan.id, { amount: 10, date: addDays(GIVEN, -1) });
    expect(early.status).toBe(400);
    expect(early.body.message).toContain('before the loan date');

    await pay(owner, loan.id, { amount: 10, date: addDays(TODAY, -5) });
    const back = await pay(owner, loan.id, { amount: 10, date: addDays(TODAY, -6) });
    expect(back.status).toBe(400);
    expect(back.body.message).toContain('before the last payment');
    const sameDay = await pay(owner, loan.id, { amount: 10, date: addDays(TODAY, -5) });
    expect(sameDay.status).toBe(201);
  });

  test('back-dated payment is allowed (after the loan date)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await pay(owner, loan.id, { amount: 100, date: addDays(GIVEN, 3) });
    expect(res.status).toBe(201);
    expect(res.body.data.payment.date).toBe(addDays(GIVEN, 3));
  });
});

// ---------------------------------------------------------------------------
describe('safety: double taps, two phones, other lenders', () => {
  test('same Idempotency-Key twice: one payment, second answer 200', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const a = await pay(owner, loan.id, { amount: 1000 }, 'pay-key-123456');
    const b = await pay(owner, loan.id, { amount: 1000 }, 'pay-key-123456');
    expect(a.status).toBe(201);
    expect(b.status).toBe(200);
    expect(b.body.data.payment.id).toBe(a.body.data.payment.id);
    expect((await getLoan(owner, loan.id)).paidTotal).toBe(1000);
  });

  test('same key at the same moment still takes the money once', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    await Promise.all([1, 2, 3].map(() => pay(owner, loan.id, { amount: 1000 }, 'race-key-123456')));
    expect((await getLoan(owner, loan.id)).paidTotal).toBe(1000);
  });

  test('two different payments at the same moment are both counted', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const results = await Promise.all([
      pay(owner, loan.id, { amount: 1000 }),
      pay(owner, loan.id, { amount: 2000 }),
      pay(owner, loan.id, { amount: 3000 }),
    ]);
    expect(results.map((r) => r.status)).toEqual([201, 201, 201]);
    const l = await getLoan(owner, loan.id);
    expect(l.paidTotal).toBe(6000);
    expect(l.totalOutstanding).toBe(112000);
    const items = (await ledger(owner, loan.id)).body.data.items;
    expect(items.filter((t) => t.type === 'payment')).toHaveLength(3);
  });

  test("another lender's loan: 404 for preview, pay, ledger and undo", async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const p = (await pay(owner, loan.id, { amount: 100 })).body.data.payment;
    const other = await registerOwner();
    expect((await preview(other, loan.id, { amount: 1 })).status).toBe(404);
    expect((await pay(other, loan.id, { amount: 1 })).status).toBe(404);
    expect((await ledger(other, loan.id)).status).toBe(404);
    expect((await undo(other, loan.id, p.id)).status).toBe(404);
    expect((await getLoan(owner, loan.id)).paidTotal).toBe(100);
  });

  test('without a token → 401', async () => {
    const res = await api().post(`/api/v1/loans/${new mongoose.Types.ObjectId()}/payments`).send({ amount: 1, mode: 'cash' });
    expect(res.status).toBe(401);
  });
});

// ---------------------------------------------------------------------------
describe('ledger and undo', () => {
  test('ledger: money given, then payments, newest first; only the latest can be undone', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    await pay(owner, loan.id, { amount: 1000, date: addDays(TODAY, -2) });
    await pay(owner, loan.id, { amount: 2000, mode: 'upi', date: addDays(TODAY, -1) });
    const items = (await ledger(owner, loan.id)).body.data.items;
    expect(items.map((t) => [t.type, t.amount])).toEqual([
      ['payment', 2000], ['payment', 1000], ['disbursal', 100000],
    ]);
    expect(items.map((t) => t.canUndo)).toEqual([true, false, false]);
    expect(items[0].mode).toBe('upi');
    expect(items[2].allocation).toBeNull();
  });

  test('undo puts the loan back exactly and keeps both entries', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const before = await getLoan(owner, loan.id);
    const p = (await pay(owner, loan.id, { amount: 25000 })).body.data.payment;

    const res = await undo(owner, loan.id, p.id);
    expect(res.status).toBe(200);
    const after = res.body.data.loan;
    for (const key of ['totalOutstanding', 'principalOutstanding', 'paidTotal', 'overdueCount', 'overdueAmount', 'installments']) {
      expect(after[key]).toEqual(before[key]);
    }
    expect(after.lastPaymentOn).toBeNull();

    const items = (await ledger(owner, loan.id)).body.data.items;
    expect(items.map((t) => t.type)).toEqual(['payment_reversal', 'payment', 'disbursal']);
    expect(items[1]).toMatchObject({ reversed: true, reason: 'Entered twice by mistake', canUndo: false });
  });

  test('undo reopens a loan that the payment had closed', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const p = (await pay(owner, loan.id, { amount: 118000 })).body.data.payment;
    const l = (await undo(owner, loan.id, p.id)).body.data.loan;
    expect(l).toMatchObject({ status: 'active', closedAt: null, totalOutstanding: 118000 });
  });

  test('undo rules: twice, not the latest, too late, no reason', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const first = (await pay(owner, loan.id, { amount: 100 })).body.data.payment;
    const second = (await pay(owner, loan.id, { amount: 200 })).body.data.payment;

    const notLatest = await undo(owner, loan.id, first.id);
    expect(notLatest.status).toBe(409);
    expect(notLatest.body.code).toBe('NOT_LATEST_PAYMENT');

    expect((await undo(owner, loan.id, second.id, 'x')).status).toBe(400); // reason too short

    expect((await undo(owner, loan.id, second.id)).status).toBe(200);
    const twice = await undo(owner, loan.id, second.id);
    expect(twice.body.code).toBe('PAYMENT_ALREADY_UNDONE');

    // the first one is now the latest, but make it 8 days old
    await mongoose.connection.collection('transactions').updateOne(
      { _id: new mongoose.Types.ObjectId(first.id) },
      { $set: { createdAt: new Date(Date.now() - 8 * 24 * 60 * 60 * 1000) } },
    );
    const late = await undo(owner, loan.id, first.id);
    expect(late.status).toBe(409);
    expect(late.body.code).toBe('UNDO_TOO_LATE');
  });

  test('after an undo, an earlier date can be used again', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const p = (await pay(owner, loan.id, { amount: 100 })).body.data.payment;
    await undo(owner, loan.id, p.id);
    const res = await pay(owner, loan.id, { amount: 100, date: addDays(TODAY, -10) });
    expect(res.status).toBe(201);
  });
});

// ---------------------------------------------------------------------------
describe('one-time and byaj loans', () => {
  test('one-time: part payments, then the rest closes it', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, {
      kind: 'one_time', borrowerId: borrower.id, principal: 50000, givenOn: GIVEN,
      dueOn: addDays(TODAY, 20), interest: { mode: 'rate', ratePercent: 6, ratePer: 'loan' },
    });
    await pay(owner, loan.id, { amount: 10000 });
    const l = (await pay(owner, loan.id, { amount: 43000 })).body.data.loan;
    expect(l).toMatchObject({ status: 'closed', totalOutstanding: 0 });
  });

  async function byajLoan(owner, borrowerId, extra = {}) {
    return createLoan(owner, {
      kind: 'byaj', borrowerId, principal: 50000, givenOn: GIVEN, interest: { ratePercent: 2 }, ...extra,
    });
  }
  const terms = (history = []) => ({
    startOn: GIVEN, principalPaise: 5000000, rateBps: 200, ratePeriod: 'month', flat: false, history,
  });

  test('byaj first, the rest returns principal; byaj then runs on what is left', async () => {
    const { owner, borrower } = await setup();
    const loan = await byajLoan(owner, borrower.id);
    const owed = byajAccruedPaise(terms(), TODAY) / 100;

    const res = await pay(owner, loan.id, { amount: owed + 20000 });
    expect(res.body.data.payment.allocation).toMatchObject({ interest: owed, principal: 20000 });
    const l = res.body.data.loan;
    expect(l).toMatchObject({
      principalOutstanding: 30000, interestAccrued: 0, monthlyInterest: 600, overdueCount: 0,
    });
  });

  test('part of the byaj paid: still late, the rest of the byaj still owed', async () => {
    const { owner, borrower } = await setup();
    const loan = await byajLoan(owner, borrower.id);
    const l = (await pay(owner, loan.id, { amount: 500 })).body.data.loan;
    const owed = byajAccruedPaise(terms(), TODAY) / 100;
    expect(l.interestAccrued).toBeCloseTo(owed - 500, 2);
    expect(l.principalOutstanding).toBe(50000);
    expect(l.overdueCount).toBeGreaterThan(0);
  });

  test('byaj loan: paying everything closes it; undo brings it back', async () => {
    const { owner, borrower } = await setup();
    const loan = await byajLoan(owner, borrower.id);
    const all = 50000 + byajAccruedPaise(terms(), TODAY) / 100;
    const res = await pay(owner, loan.id, { amount: all });
    expect(res.body.data.loan).toMatchObject({ status: 'closed', totalOutstanding: 0 });

    const back = (await undo(owner, loan.id, res.body.data.payment.id)).body.data.loan;
    expect(back).toMatchObject({ status: 'active', principalOutstanding: 50000 });
    expect(back.totalOutstanding).toBeCloseTo(all, 2);
  });

  test('older byaj loans (no "kind") take payments too', async () => {
    const { owner, borrower } = await setup();
    const res = await api().post('/api/v1/loans').set('Authorization', owner.auth).send({
      borrowerId: borrower.id, principal: 50000, ratePercent: 2, startDate: GIVEN,
    });
    const p = await pay(owner, res.body.data.loan.id, { amount: 1000 });
    expect(p.status).toBe(201);
    expect(p.body.data.payment.allocation.interest).toBe(1000);
  });

  test('due dates used above: two monthly dates have passed', () => {
    expect(dueDates({ frequency: 'monthly', count: 3, givenOn: GIVEN }).filter((d) => d < TODAY)).toHaveLength(2);
  });
});
