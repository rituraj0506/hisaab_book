/**
 * Step 6 — settle early with a discount on interest (P7) and cancel a wrong loan (P8).
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays, byajAccruedPaise } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const GIVEN = addDays(TODAY, -70);

async function setup() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name: 'Sandeep' });
  return { owner, borrower };
}
const createLoan = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set('Authorization', owner.auth).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const loanA = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 100000,
  givenOn: GIVEN,
  interest: { mode: 'rate', ratePercent: 18, ratePer: 'loan' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});
const auth = (owner) => ({ Authorization: owner.auth });
const getLoan = async (owner, id) => (await api().get(`/api/v1/loans/${id}`).set(auth(owner))).body.data.loan;
const quote = (owner, id, q = '') => api().get(`/api/v1/loans/${id}/settlement${q}`).set(auth(owner));
const settle = (owner, id, body, key) => {
  const req = api().post(`/api/v1/loans/${id}/settle`).set(auth(owner));
  if (key) req.set('Idempotency-Key', key);
  return req.send({ mode: 'cash', ...body });
};
const pay = (owner, id, body) =>
  api().post(`/api/v1/loans/${id}/payments`).set(auth(owner)).send({ mode: 'cash', ...body });
const cancel = (owner, id, reason = 'Wrong borrower chosen') =>
  api().post(`/api/v1/loans/${id}/cancel`).set(auth(owner)).send({ reason });
const ledger = async (owner, id) =>
  (await api().get(`/api/v1/loans/${id}/transactions`).set(auth(owner))).body.data.items;

// ---------------------------------------------------------------------------
describe('settle early', () => {
  test('quote: everything left, and the most interest that can be let go', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await quote(owner, loan.id);
    expect(res.status).toBe(200);
    expect(res.body.data.settlement).toEqual({
      date: TODAY, charges: 0, penalty: 0, interest: 18000, principal: 100000, total: 118000, maxDiscount: 18000,
    });
  });

  test('after two kishte: settle with the whole future interest let go', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    await pay(owner, loan.id, { amount: 19666.66 });
    const q = (await quote(owner, loan.id)).body.data.settlement;
    expect(q).toMatchObject({ interest: 15000, principal: 83333.34, total: 98333.34, maxDiscount: 15000 });

    const res = await settle(owner, loan.id, { discount: 15000, mode: 'upi', note: 'Closed early' });
    expect(res.status).toBe(201);
    expect(res.body.message).toBe('Loan settled');
    expect(res.body.data.payment).toMatchObject({ amount: 83333.34, mode: 'upi', note: 'Closed early' });
    expect(res.body.data.payment.allocation).toMatchObject({ discount: 15000, interest: 0, principal: 83333.34 });
    expect(res.body.data.loan).toMatchObject({ status: 'closed', closedAt: TODAY, totalOutstanding: 0, percentRepaid: 100 });
    expect(res.body.data.loan.installments.every((k) => k.status === 'paid')).toBe(true);
  });

  test('a part discount comes off the last kishte first', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await settle(owner, loan.id, { discount: 2000 });
    expect(res.body.data.payment.amount).toBe(116000);
    const kishte = res.body.data.loan.installments;
    expect(kishte[11].interest).toBe(1500); // its 1,500 was let go…
    expect(kishte.every((k) => k.due === 0)).toBe(true); // …and everything is cleared
  });

  test('no discount: pays everything', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await settle(owner, loan.id, {});
    expect(res.body.data.payment.amount).toBe(118000);
    expect(res.body.data.loan.status).toBe('closed');
  });

  test('penalties are part of the settlement and not discounted', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id, { penalty: { amount: 500 } }));
    const q = (await quote(owner, loan.id)).body.data.settlement;
    expect(q).toMatchObject({ penalty: 1000, interest: 18000, total: 119000, maxDiscount: 18000 });
    const res = await settle(owner, loan.id, { discount: 18000 });
    expect(res.body.data.payment.amount).toBe(101000);
  });

  test('discount above the interest left → 400; nothing changes', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await settle(owner, loan.id, { discount: 18000.01 });
    expect(res.status).toBe(400);
    expect(res.body.message).toContain('at most the interest still left (₹18000.00)');
    expect((await getLoan(owner, loan.id)).status).toBe('active');
  });

  test('undo of a settlement brings the loan and the discount back', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const before = await getLoan(owner, loan.id);
    const s = (await settle(owner, loan.id, { discount: 5000 })).body.data.payment;
    const res = await api().post(`/api/v1/loans/${loan.id}/payments/${s.id}/undo`).set(auth(owner)).send({ reason: 'Borrower did not pay' });
    expect(res.status).toBe(200);
    const after = res.body.data.loan;
    expect(after).toMatchObject({ status: 'active', closedAt: null, totalOutstanding: 118000 });
    expect(after.installments).toEqual(before.installments);
    expect((await quote(owner, loan.id)).body.data.settlement.maxDiscount).toBe(18000);
  });

  test('same Idempotency-Key twice settles once', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const a = await settle(owner, loan.id, { discount: 1000 }, 'settle-key-123');
    const b = await settle(owner, loan.id, { discount: 1000 }, 'settle-key-123');
    expect(a.status).toBe(201);
    expect(b.status).toBe(200);
    expect(b.body.data.payment.id).toBe(a.body.data.payment.id);
  });

  test('closed loan: no settlement; validation', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    expect((await settle(owner, loan.id, { discount: -1 })).status).toBe(400);
    const noMode = await api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner)).send({});
    expect(noMode.status).toBe(400);
    await settle(owner, loan.id, {});
    const again = await settle(owner, loan.id, {});
    expect(again.status).toBe(409);
    expect(again.body.code).toBe('LOAN_CLOSED');
    expect((await quote(owner, loan.id)).status).toBe(409);
  });

  test('byaj loan: let go part of the byaj, pay the rest and principal', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, {
      kind: 'byaj', borrowerId: borrower.id, principal: 50000, givenOn: GIVEN, interest: { ratePercent: 2 },
    });
    const owed = byajAccruedPaise({
      startOn: GIVEN, principalPaise: 5000000, rateBps: 200, ratePeriod: 'month', flat: false, history: [],
    }, TODAY) / 100;
    const q = (await quote(owner, loan.id)).body.data.settlement;
    expect(q).toMatchObject({ interest: owed, principal: 50000, maxDiscount: owed });

    const res = await settle(owner, loan.id, { discount: 100 });
    expect(res.body.data.payment.amount).toBeCloseTo(50000 + owed - 100, 2);
    expect(res.body.data.loan).toMatchObject({ status: 'closed', totalOutstanding: 0 });

    const undo = await api().post(`/api/v1/loans/${loan.id}/payments/${res.body.data.payment.id}/undo`)
      .set(auth(owner)).send({ reason: 'Wrong' });
    expect(undo.body.data.loan.totalOutstanding).toBeCloseTo(50000 + owed, 2);
  });
});

// ---------------------------------------------------------------------------
describe('cancel a wrong loan', () => {
  // BUG-10 (fixed): "cancelled on" was the UTC day, so a loan cancelled between 00:00 and
  // 05:30 India time showed the day before.
  test.each([
    ['2026-12-07T20:30:00Z', '2026-12-08'], // 8 Dec, 2:00 am in India
    ['2026-12-07T18:29:00Z', '2026-12-07'], // 7 Dec, 11:59 pm in India
    ['2026-12-07T18:30:00Z', '2026-12-08'], // 8 Dec, midnight in India
  ])('cancelled at %s (UTC) shows the India day %s', async (moment, day) => {
    const Loan = require('../src/modules/loans/loan.model');
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    expect((await cancel(owner, loan.id)).status).toBe(200);
    await Loan.updateOne({ _id: loan.id }, { cancelledAt: new Date(moment) });
    const res = await api().get(`/api/v1/loans/${loan.id}`).set(auth(owner));
    expect(res.body.data.loan.cancelledAt).toBe(day);
  });

  test('no payments: cancelled, owes nothing, out of totals, kept in history', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await cancel(owner, loan.id);
    expect(res.status).toBe(200);
    expect(res.body.message).toBe('Loan cancelled');
    expect(res.body.data.loan).toMatchObject({
      status: 'cancelled', cancelledAt: TODAY, cancelReason: 'Wrong borrower chosen',
      totalOutstanding: 0, overdueCount: 0, nextDue: null,
    });
    expect(res.body.data.loan.installments.every((k) => k.status === 'cancelled' && k.due === 0)).toBe(true);

    const counts = (await api().get('/api/v1/loans/counts').set(auth(owner))).body.data.counts;
    expect(counts).toEqual({ active: 0, closed: 0, cancelled: 1 });
    const b = (await api().get(`/api/v1/borrowers/${borrower.id}`).set(auth(owner))).body.data.borrower;
    expect(b.loans).toEqual({ activeCount: 0, totalOutstanding: 0 });
    const list = (await api().get('/api/v1/loans?status=cancelled').set(auth(owner))).body.data.items;
    expect(list.map((l) => l.id)).toEqual([loan.id]);

    const items = await ledger(owner, loan.id);
    expect(items[0]).toMatchObject({ type: 'loan_cancelled', amount: 100000, reason: 'Wrong borrower chosen' });
  });

  test('a cancelled loan takes no payment, penalty, settlement or second cancel', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    await cancel(owner, loan.id);
    for (const res of [
      await pay(owner, loan.id, { amount: 10 }),
      await api().post(`/api/v1/loans/${loan.id}/penalties`).set(auth(owner)).send({ action: 'add', amount: 1, kishtNo: 1, reason: 'Late' }),
      await settle(owner, loan.id, {}),
      await cancel(owner, loan.id),
    ]) {
      expect(res.status).toBe(409);
      expect(res.body.code).toBe('LOAN_CANCELLED');
    }
  });

  test('with a payment: refused; after undoing it: allowed', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const p = (await pay(owner, loan.id, { amount: 100 })).body.data.payment;
    const refused = await cancel(owner, loan.id);
    expect(refused.status).toBe(409);
    expect(refused.body.code).toBe('LOAN_HAS_PAYMENTS');

    await api().post(`/api/v1/loans/${loan.id}/payments/${p.id}/undo`).set(auth(owner)).send({ reason: 'Wrong loan' });
    expect((await cancel(owner, loan.id)).status).toBe(200);
  });

  test('reason needed; another lender gets 404', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    expect((await cancel(owner, loan.id, 'x')).status).toBe(400);
    const other = await registerOwner();
    expect((await cancel(other, loan.id)).status).toBe(404);
    expect((await getLoan(owner, loan.id)).status).toBe('active');
  });

  test('a borrower whose only loan was cancelled can be deleted (kept as past)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    await cancel(owner, loan.id);
    const res = await api().delete(`/api/v1/borrowers/${borrower.id}`).set(auth(owner));
    expect(res.status).toBe(200);
  });
});
