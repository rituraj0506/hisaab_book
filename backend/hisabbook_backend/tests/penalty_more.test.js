/**
 * Module 6 (penalty) — deeper checks on top of penalty.test.js:
 * money rules over a random run of kisht / penalty payments, adds, waives and undos;
 * a waive followed by a back-dated payment; bad inputs; a retried add.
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
async function createLoan(o, body) {
  const res = await api().post('/api/v1/loans').set(auth(o)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
}
/** ₹8,000, 8 weekly kishte of ₹1,000 (no interest), ₹100 penalty; given 30 days ago → 4 late. */
const loanP = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 8000,
  givenOn: addDays(TODAY, -30),
  interest: { mode: 'amount', amount: 0 },
  emi: { count: 8, frequency: 'weekly' },
  penalty: { amount: 100, graceDays: 0 },
  ...extra,
});
const pay = (o, id, body, key) => {
  const req = api().post(`/api/v1/loans/${id}/payments`).set(auth(o));
  if (key) req.set('Idempotency-Key', key);
  return req.send({ mode: 'cash', date: TODAY, ...body });
};
const penalty = (o, id, body, key) => {
  const req = api().post(`/api/v1/loans/${id}/penalties`).set(auth(o));
  if (key) req.set('Idempotency-Key', key);
  return req.send({ reason: 'Late again', ...body });
};
const getLoan = async (o, id) => (await api().get(`/api/v1/loans/${id}`).set(auth(o))).body.data.loan;

function rng(seed) {
  let s = seed;
  return () => {
    s = (s * 1103515245 + 12345) % 2147483648;
    return s / 2147483648;
  };
}

/** total = paid + waived + left, per kisht and for the loan; nothing below 0. */
function checkPenaltyBooks(l, label) {
  for (const k of l.installments) {
    expect(paise(k.penaltyLeft)).toBeGreaterThanOrEqual(0);
  }
  expect([label, paise(l.penaltyTotal)]).toEqual([
    label,
    paise(l.penaltyPaid) + paise(l.penaltyWaived) + paise(l.penaltyLeft),
  ]);
  expect(paise(l.totalOutstanding)).toBe(paise(l.kishteLeft) + paise(l.penaltyLeft) + paise(l.pendingCharges ?? 0));
  expect(l.status).toBe(paise(l.totalOutstanding) === 0 ? 'closed' : 'active');
}

describe('money rules over 40 random penalty steps', () => {
  test('kisht / penalty payments, adds, waives, undos: the penalty books always balance', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    const r = rng(11);
    const live = [];
    for (let step = 0; step < 40; step += 1) {
      const l = await getLoan(owner, loan.id);
      if (l.status === 'closed') break;
      const roll = r();
      const lateKisht = l.installments.find((k) => k.status === 'overdue' || paise(k.penaltyLeft) > 0) ?? l.installments[0];
      let res;
      if (roll < 0.25 && paise(l.kishteLeft) > 0) {
        res = await pay(owner, loan.id, { amount: Math.max(1, Math.round(r() * paise(l.kishteLeft))) / 100 });
        live.push(res.body.data.payment.id);
      } else if (roll < 0.45 && paise(l.penaltyLeft) > 0) {
        res = await pay(owner, loan.id, { amount: Math.max(1, Math.round(r() * paise(l.penaltyLeft))) / 100, purpose: 'penalty' });
        live.push(res.body.data.payment.id);
      } else if (roll < 0.6) {
        res = await penalty(owner, loan.id, { action: 'add', amount: 50, kishtNo: lateKisht.no });
      } else if (roll < 0.75 && paise(lateKisht.penaltyLeft) > 0) {
        res = await penalty(owner, loan.id, { action: 'waive', amount: Math.max(1, Math.round(r() * paise(lateKisht.penaltyLeft))) / 100, kishtNo: lateKisht.no });
      } else if (live.length) {
        res = await api().post(`/api/v1/loans/${loan.id}/payments/${live.pop()}/undo`).set(auth(owner)).send({ reason: 'Typed wrong' });
      } else {
        continue;
      }
      expect([step, res.status < 300]).toEqual([step, true]);
      checkPenaltyBooks(await getLoan(owner, loan.id), `step ${step}`);
    }
  }, 180000);
});

describe('waive, then a back-dated payment shows the kisht was paid in time', () => {
  // BUG-14 (fixed): the waive stayed counted after the penalty itself went away, so the
  // books showed total 300 = paid 0 + waived 100 + left 300 (400).
  test('the waived amount never stays bigger than the penalty (books still balance) (BUG-14)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    let l = await getLoan(owner, loan.id);
    const k1 = l.installments[0];
    expect(k1.penaltyLeft).toBe(100);
    expect((await penalty(owner, loan.id, { action: 'waive', amount: 100, kishtNo: 1 })).status).toBe(200);
    // The borrower had paid kisht 1 on its due date; the lender enters it now.
    expect((await pay(owner, loan.id, { amount: 1000, date: k1.dueOn })).status).toBe(201);
    l = await getLoan(owner, loan.id);
    checkPenaltyBooks(l, 'after back-dated payment');
  });
});

describe('bad inputs', () => {
  test.each([
    ['no kisht', { action: 'add', amount: 50 }, 400],
    ['kisht 99', { action: 'add', amount: 50, kishtNo: 99 }, 404],
    ['kisht 0', { action: 'add', amount: 50, kishtNo: 0 }, 400],
    ['amount 0', { action: 'add', amount: 0, kishtNo: 1 }, 400],
    ['unknown action', { action: 'double', amount: 50, kishtNo: 1 }, 400],
    ['reason too short', { action: 'add', amount: 50, kishtNo: 1, reason: 'no' }, 400],
    ['waive more than left', { action: 'waive', amount: 100.01, kishtNo: 1 }, 400],
    ['waive on a kisht with no penalty', { action: 'waive', amount: 1, kishtNo: 8 }, 400],
  ])('%s → %i, nothing changes', async (_l, body, status) => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    const before = await getLoan(owner, loan.id);
    const res = await penalty(owner, loan.id, body);
    expect(res.status).toBe(status);
    const after = await getLoan(owner, loan.id);
    expect(after.penaltyLeft).toBe(before.penaltyLeft);
  });

  test('a cancelled loan: no penalty changes', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    await api().post(`/api/v1/loans/${loan.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan' });
    const res = await penalty(owner, loan.id, { action: 'add', amount: 50, kishtNo: 1 });
    expect(res.status).toBeGreaterThanOrEqual(400);
    expect(res.status).toBeLessThan(500);
  });

  test('penalty payment of more than is left → 400 with the amount left', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    const res = await pay(owner, loan.id, { amount: 400.01, purpose: 'penalty' });
    expect(res.status).toBe(400);
    expect(res.body.message).toContain('₹400');
  });
});

describe('a retried penalty change', () => {
  // BUG-13 (fixed): adding / waiving a penalty had no Idempotency-Key. Save → timeout (but saved) →
  // the lender taps Save again → the penalty is added twice; the borrower is charged double.
  test('same key twice adds the penalty once (BUG-13)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    const a = await penalty(owner, loan.id, { action: 'add', amount: 50, kishtNo: 1 }, 'pen-123456789');
    const b = await penalty(owner, loan.id, { action: 'add', amount: 50, kishtNo: 1 }, 'pen-123456789');
    expect(a.status).toBe(200);
    expect(b.status).toBe(200);
    expect(await Transaction.countDocuments({ type: 'penalty_added' })).toBe(1);
    expect((await getLoan(owner, loan.id)).installments[0].penaltyLeft).toBe(150);
    // Another amount with the same key is refused.
    const c = await penalty(owner, loan.id, { action: 'add', amount: 70, kishtNo: 1 }, 'pen-123456789');
    expect(c.status).toBe(409);
    expect(c.body.code).toBe('PENALTY_ALREADY_SAVED');
  });

  test('waive retried with the same key: waived once, not refused', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    const body = { action: 'waive', amount: 100, kishtNo: 1 };
    expect((await penalty(owner, loan.id, body, 'wv-123456789')).status).toBe(200);
    expect((await penalty(owner, loan.id, body, 'wv-123456789')).status).toBe(200);
    expect(await Transaction.countDocuments({ type: 'penalty_waived' })).toBe(1);
  });

  test('two taps at the same moment with one key: added once', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    const body = { action: 'add', amount: 50, kishtNo: 2 };
    await Promise.all([1, 2, 3].map(() => penalty(owner, loan.id, body, 'pr-123456789')));
    expect(await Transaction.countDocuments({ type: 'penalty_added' })).toBe(1);
  });

  test('without a key it works as before; a too-short key → 400', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanP(borrower.id));
    expect((await penalty(owner, loan.id, { action: 'add', amount: 50, kishtNo: 1 })).status).toBe(200);
    expect((await penalty(owner, loan.id, { action: 'add', amount: 50, kishtNo: 1 }, 'short')).status).toBe(400);
  });
});
