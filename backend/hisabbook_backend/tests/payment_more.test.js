/**
 * Module 5 (collect payment) — deeper checks on top of payment / payment_allocation / receipt:
 * money rules over a long random run of payments and undos, bad inputs, closed and
 * cancelled loans, and a retry after changing the amount.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');
const Transaction = require('../src/modules/transactions/transaction.model');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (o) => ({ Authorization: o.auth });
const paise = (r) => Math.round(r * 100);

async function setup() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner);
  return { owner, borrower };
}
async function createLoan(owner, body) {
  const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
}
/** ₹10,000, 12% on the loan, 8 weekly kishte; given 30 days ago (4 kishte late), no penalty. */
const loanW = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 10000,
  givenOn: addDays(TODAY, -30),
  interest: { mode: 'rate', ratePercent: 12, ratePer: 'loan' },
  emi: { count: 8, frequency: 'weekly' },
  ...extra,
});
const pay = (o, id, body, key) => {
  const req = api().post(`/api/v1/loans/${id}/payments`).set(auth(o));
  if (key) req.set('Idempotency-Key', key);
  return req.send({ mode: 'cash', ...body });
};
const undo = (o, id, pid) =>
  api().post(`/api/v1/loans/${id}/payments/${pid}/undo`).set(auth(o)).send({ reason: 'Typed wrong' });
const getLoan = async (o, id) => (await api().get(`/api/v1/loans/${id}`).set(auth(o))).body.data.loan;

function rng(seed) {
  let s = seed;
  return () => {
    s = (s * 1103515245 + 12345) % 2147483648;
    return s / 2147483648;
  };
}

describe('money rules over 40 random payments and undos', () => {
  test('after every step: paid + left = total, ledger = paid, closed only at 0, never negative', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    const total = paise(loan.installmentsTotal);
    const r = rng(7);
    const live = []; // payment ids not undone, oldest first
    for (let step = 0; step < 40; step += 1) {
      const l = await getLoan(owner, loan.id);
      const left = paise(l.kishteLeft);
      if (live.length && (r() < 0.25 || left === 0)) {
        const id = live.pop(); // only the latest can be undone
        expect((await undo(owner, loan.id, id)).status).toBe(200);
      } else if (left > 0) {
        const amountPaise = Math.max(1, Math.min(left, Math.round(r() * 400000)));
        const res = await pay(owner, loan.id, { amount: amountPaise / 100 });
        expect([step, res.status]).toEqual([step, 201]);
        live.push(res.body.data.payment.id);
      }
      const after = await getLoan(owner, loan.id);
      const kishtPaid = after.installments.reduce((s, k) => s + paise(k.paid), 0);
      expect([step, kishtPaid + paise(after.kishteLeft)]).toEqual([step, total]);
      expect(paise(after.paidTotal)).toBe(kishtPaid);
      const ledger = await Transaction.find({ loanId: loan.id, type: 'payment', reversedAt: null }).lean();
      expect(ledger.reduce((s, t) => s + t.amountPaise, 0)).toBe(kishtPaid);
      for (const k of after.installments) {
        expect(paise(k.due)).toBeGreaterThanOrEqual(0);
        expect(paise(k.paid)).toBeLessThanOrEqual(paise(k.total));
      }
      expect(after.status).toBe(paise(after.kishteLeft) === 0 ? 'closed' : 'active');
      expect(after.percentRepaid).toBeLessThanOrEqual(100);
    }
  }, 180000);
});

describe('bad inputs and loan states', () => {
  test.each([
    ['3 decimals', { amount: 10.001 }],
    ['zero', { amount: 0 }],
    ['negative', { amount: -1 }],
    ['amount as text', { amount: '100' }],
    ['unknown mode', { amount: 100, mode: 'cheque' }],
    ['unknown purpose', { amount: 100, purpose: 'charges' }],
    ['impossible date', { amount: 100, date: '2026-02-30' }],
    ['future date', { amount: 100, date: addDays(TODAY, 1) }],
    ['note of 201', { amount: 100, note: 'n'.repeat(201) }],
  ])('%s → 400, nothing saved', async (_l, body) => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    const res = await pay(owner, loan.id, body);
    expect(res.status).toBe(400);
    expect(await Transaction.countDocuments({ type: 'payment' })).toBe(0);
  });

  test('a cancelled loan takes no payment', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    expect((await api().post(`/api/v1/loans/${loan.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan' })).status).toBe(200);
    const res = await pay(owner, loan.id, { amount: 100 });
    expect(res.status).toBeGreaterThanOrEqual(400);
    expect(res.status).toBeLessThan(500);
    expect(await Transaction.countDocuments({ type: 'payment' })).toBe(0);
  });

  test('a payment on the loan date itself is fine; the day before is refused', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    expect((await pay(owner, loan.id, { amount: 100, date: loan.givenOn })).status).toBe(201);
    expect((await pay(owner, loan.id, { amount: 100, date: addDays(loan.givenOn, -1) })).status).toBe(400);
  });

  test('a note is kept, trimmed, and shown in the history', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    await pay(owner, loan.id, { amount: 100, mode: 'upi', note: '  GPay ref 123  ' });
    const items = (await api().get(`/api/v1/loans/${loan.id}/transactions`).set(auth(owner))).body.data.items;
    expect(items[0]).toMatchObject({ mode: 'upi', note: 'GPay ref 123', amount: 100 });
  });
});

describe('retry after changing the amount', () => {
  // BUG-12 (fixed): the collect sheet keeps one Idempotency-Key. If the first Collect timed out but
  // was saved, and the lender then changes the amount (or kisht ↔ penalty) and collects again,
  // the server answers with the FIRST payment as if the new one was saved.
  test('same key, different amount → 409, the first payment named (BUG-12)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    const first = await pay(owner, loan.id, { amount: 500 }, 'sheet-123456789');
    expect(first.status).toBe(201);
    const res = await pay(owner, loan.id, { amount: 600 }, 'sheet-123456789');
    expect(res.status).toBe(409);
    expect(res.body.code).toBe('PAYMENT_ALREADY_SAVED');
    expect(res.body.message).toBe(
      `₹500 was already saved for this loan a moment ago (receipt ${first.body.data.payment.receiptNo}). Check History before collecting again.`,
    );
    expect(await Transaction.countDocuments({ type: 'payment' })).toBe(1);
  });

  test('same key on another loan → 409, never the other loan\'s payment (BUG-12)', async () => {
    const { owner, borrower } = await setup();
    const a = await createLoan(owner, loanW(borrower.id));
    const b = await createLoan(owner, loanW(borrower.id));
    await pay(owner, a.id, { amount: 500 }, 'sheet-abcdefghij');
    const res = await pay(owner, b.id, { amount: 500 }, 'sheet-abcdefghij');
    expect(res.status).toBe(409);
    expect((await getLoan(owner, b.id)).paidTotal).toBe(0);
  });

  test('same key, same details (double tap / retry) still answers with the first payment', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    const a = await pay(owner, loan.id, { amount: 500, mode: 'upi' }, 'tap-123456789');
    const b = await pay(owner, loan.id, { amount: 500, mode: 'upi' }, 'tap-123456789');
    expect(b.status).toBe(200);
    expect(b.body.data.payment.id).toBe(a.body.data.payment.id);
  });

  test.each([
    ['another mode', { mode: 'cash' }],
    ['another date', { date: addDays(TODAY, -1) }],
    ['penalty instead of kisht', { purpose: 'penalty' }],
  ])('same key, %s → 409', async (_l, change) => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id, { penalty: { amount: 100, graceDays: 0 } }));
    await pay(owner, loan.id, { amount: 50, mode: 'upi', date: TODAY }, 'chg-123456789');
    const res = await pay(owner, loan.id, { amount: 50, mode: 'upi', date: TODAY, ...change }, 'chg-123456789');
    expect(res.status).toBe(409);
  });

  test('payments saved before this change (no purpose stored) still replay', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    await pay(owner, loan.id, { amount: 50, date: TODAY }, 'old-123456789');
    await Transaction.updateMany({ type: 'payment' }, { $unset: { purpose: 1 } });
    expect((await pay(owner, loan.id, { amount: 50, date: TODAY }, 'old-123456789')).status).toBe(200);
  });

  test('settle: same key + same discount replays; another discount → 409', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    const settle = (discount) => api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner))
      .set('Idempotency-Key', 'settle-123456789').send({ mode: 'cash', discount, date: TODAY });
    expect((await settle(100)).status).toBe(201);
    expect((await settle(100)).status).toBe(200);
    expect((await settle(200)).status).toBe(409);
  });

  test('two taps at once with different amounts: one payment, the other 409', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanW(borrower.id));
    const [a, b] = await Promise.all([
      pay(owner, loan.id, { amount: 100, date: TODAY }, 'race2-123456789'),
      pay(owner, loan.id, { amount: 200, date: TODAY }, 'race2-123456789'),
    ]);
    expect([a.status, b.status].sort()).toEqual([201, 409]);
    expect(await Transaction.countDocuments({ type: 'payment' })).toBe(1);
  });
});
