/**
 * Client requirement R4 (Step C, 7 Dec 2026): loan and borrower statements to share, and the
 * interest summary every loan now carries (total / paid / waived / left).
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays, byajAccruedPaise } = require('../src/modules/loans/engine');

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
const pay = async (owner, id, body) => {
  const res = await api().post(`/api/v1/loans/${id}/payments`).set(auth(owner)).send({ mode: 'cash', ...body });
  if (res.status !== 201) throw new Error(`pay ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.payment;
};
const loanStatement = (owner, id) => api().get(`/api/v1/loans/${id}/statement`).set(auth(owner));
const borrowerStatement = (owner, id, q = '') => api().get(`/api/v1/borrowers/${id}/statement${q}`).set(auth(owner));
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

describe('interest summary on every loan', () => {
  test('EMI: total as scheduled, paid with kishte, left', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id));
    expect(loan.interestSummary).toEqual({ total: 18000, paid: 0, waived: 0, left: 18000 });
    await pay(owner, loan.id, { amount: 9833.33 * 2 });
    const l = (await api().get(`/api/v1/loans/${loan.id}`).set(auth(owner))).body.data.loan;
    expect(l.interestSummary).toEqual({ total: 18000, paid: 3000, waived: 0, left: 15000 });
    expect(l.principalPaid).toBe(16666.66);
  });

  test('interest taken at payout counts as paid', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, { upfrontInterest: true }));
    expect(loan.interestSummary).toEqual({ total: 18000, paid: 18000, waived: 0, left: 0 });
  });

  test('settled early: the discount is "waived", nothing left', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id));
    const s = await api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner)).send({ mode: 'cash', discount: 15000 });
    expect(s.body.data.loan.interestSummary).toEqual({ total: 18000, paid: 3000, waived: 15000, left: 0 });
  });

  test('byaj (older loans): counted up to today, paid, left', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, {
      kind: 'byaj', borrowerId: borrower.id, principal: 50000, givenOn: GIVEN,
      interest: { ratePercent: 2, ratePer: 'month', method: 'reducing' },
    });
    await pay(owner, loan.id, { amount: 1000 });
    const l = (await api().get(`/api/v1/loans/${loan.id}`).set(auth(owner))).body.data.loan;
    const counted = byajAccruedPaise({
      startOn: GIVEN, principalPaise: 5000000, rateBps: 200, ratePeriod: 'month', flat: false, history: [],
    }, TODAY) / 100;
    expect(l.interestSummary).toEqual({ total: counted, paid: 1000, waived: 0, left: Math.round((counted - 1000) * 100) / 100 });
  });
});

describe('GET /loans/:id/statement', () => {
  test('the loan, its ledger oldest first (undone payment marked, no reversal rows) and money received', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, { penalty: { amount: 500, graceDays: 0 } }));
    await pay(owner, loan.id, { amount: 9833.33 });
    await pay(owner, loan.id, { amount: 300, purpose: 'penalty' });
    const wrong = await pay(owner, loan.id, { amount: 50 });
    await api().post(`/api/v1/loans/${loan.id}/payments/${wrong.id}/undo`).set(auth(owner)).send({ reason: 'Typo' });

    const res = await loanStatement(owner, loan.id);
    expect(res.status).toBe(200);
    const s = res.body.data.statement;
    expect(s.asOf).toBe(TODAY);
    expect(s.loan).toMatchObject({ id: loan.id, borrower: { name: 'Sandeep' }, penaltyLeft: 700, kishteLeft: 108166.67 });
    expect(s.loan.installments).toHaveLength(12);
    expect(s.transactions.map((t) => [t.type, t.amount, t.reversed])).toEqual([
      ['disbursal', 100000, false],
      ['payment', 9833.33, false],
      ['payment', 300, false],
      ['payment', 50, true],
    ]);
    expect(s.transactions[1]).toMatchObject({ receiptNo: 'R-0001', purpose: 'kisht', canUndo: false });
    expect(s.transactions[2]).toMatchObject({ receiptNo: 'R-0002', purpose: 'penalty' });
    expect(s.received).toEqual({
      count: 2, amount: 10133.33, interest: 1500, principal: 8333.33, penalty: 300, charges: 0, discount: 0,
    });
  });

  test('another lender: 404', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id));
    const other = await registerOwner();
    expect((await loanStatement(other, loan.id)).status).toBe(404);
  });
});

describe('GET /borrowers/:id/statement', () => {
  test('every loan except cancelled, oldest first, with totals; "open" keeps only open loans', async () => {
    const { owner, borrower } = await setup();
    const old = await create(owner, loanA(borrower.id, { givenOn: addDays(TODAY, -200), principal: 10000 }));
    await api().post(`/api/v1/loans/${old.id}/settle`).set(auth(owner)).send({ mode: 'cash' }); // closed
    const open = await create(owner, loanA(borrower.id));
    await pay(owner, open.id, { amount: 9833.33 });
    const wrong = await create(owner, loanA(borrower.id));
    await api().post(`/api/v1/loans/${wrong.id}/cancel`).set(auth(owner)).send({ reason: 'Typo' });

    const all = (await borrowerStatement(owner, borrower.id)).body.data.statement;
    expect(all.borrower).toMatchObject({ id: borrower.id, name: 'Sandeep' });
    expect(all.loans.map((p) => [p.loan.id, p.loan.status])).toEqual([[old.id, 'closed'], [open.id, 'active']]);
    expect(all.totals).toMatchObject({
      loans: 2, openLoans: 1, loanAmount: 110000, received: 11800 + 9833.33, totalLeft: 108166.67,
      kishteLeft: 108166.67, interestLeft: 16500, lateAmount: 9833.33,
    });

    const onlyOpen = (await borrowerStatement(owner, borrower.id, '?scope=open')).body.data.statement;
    expect(onlyOpen.loans.map((p) => p.loan.id)).toEqual([open.id]);
    expect((await borrowerStatement(owner, borrower.id, '?scope=later')).status).toBe(400);
  });

  test('a deleted borrower still gets a statement; another lender gets 404', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, { principal: 10000 }));
    await api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner)).send({ mode: 'cash' });
    const del = await api().delete(`/api/v1/borrowers/${borrower.id}`).set(auth(owner));
    expect(del.status).toBe(200);
    const res = await borrowerStatement(owner, borrower.id);
    expect(res.status).toBe(200);
    expect(res.body.data.statement.loans).toHaveLength(1);
    const other = await registerOwner();
    expect((await borrowerStatement(other, borrower.id)).status).toBe(404);
  });

  test('no loans: empty statement with zero totals', async () => {
    const { owner, borrower } = await setup();
    const s = (await borrowerStatement(owner, borrower.id)).body.data.statement;
    expect(s.loans).toEqual([]);
    expect(s.totals).toMatchObject({ loans: 0, received: 0, totalLeft: 0 });
  });
});

// Module 9 (statement) — the numbers on a statement always agree with each other.
describe('statement numbers agree', () => {
  const paise = (r) => Math.round(r * 100);

  async function busyLoan(owner, borrowerId, extra = {}) {
    const loan = await create(owner, loanA(borrowerId, {
      penalty: { amount: 250, graceDays: 0 },
      charges: [{ name: 'File', amount: 300 }],
      chargesCollection: 'separate',
      ...extra,
    }));
    await pay(owner, loan.id, { amount: 300 }); // charges first
    await pay(owner, loan.id, { amount: 12000 });
    await pay(owner, loan.id, { amount: 250, purpose: 'penalty' });
    const undone = await pay(owner, loan.id, { amount: 999 });
    await api().post(`/api/v1/loans/${loan.id}/payments/${undone.id}/undo`).set(auth(owner)).send({ reason: 'Typed wrong' });
    return loan;
  }

  test('received = interest + principal + penalty + charges; principal and interest match the loan', async () => {
    const { owner, borrower } = await setup();
    const loan = await busyLoan(owner, borrower.id);
    const s = (await loanStatement(owner, loan.id)).body.data.statement;
    const r = s.received;
    expect(r.count).toBe(3); // the undone one is left out
    expect(r.amount).toBe(12550);
    expect(paise(r.amount)).toBe(paise(r.interest) + paise(r.principal) + paise(r.penalty) + paise(r.charges));
    expect(r.principal).toBe(s.loan.principalPaid);
    expect(r.interest).toBe(s.loan.interestSummary.paid);
    expect(r.penalty).toBe(s.loan.penaltyPaid);
    expect(paise(s.loan.totalOutstanding)).toBe(paise(s.loan.kishteLeft) + paise(s.loan.penaltyLeft) + paise(s.loan.pendingCharges));
    // The undone payment shows as undone; no separate reversal row.
    expect(s.transactions.filter((t) => t.reversed)).toHaveLength(1);
    expect(s.transactions.some((t) => t.type === 'payment_reversal')).toBe(false);
  }, 180000);

  test('upfront interest counts as interest paid on the statement', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, { upfrontInterest: true }));
    const s = (await loanStatement(owner, loan.id)).body.data.statement;
    expect(s.loan.interestSummary).toMatchObject({ total: 18000, paid: 18000, left: 0 });
  });

  test('borrower statement totals are the sum of its loans (three loans, odd paise)', async () => {
    const { owner, borrower } = await setup();
    await busyLoan(owner, borrower.id);
    const b = await create(owner, loanA(borrower.id, { principal: 3333.33, emi: { count: 7, frequency: 'weekly' } }));
    await pay(owner, b.id, { amount: 101.01 });
    const c = await create(owner, loanA(borrower.id, { principal: 5000 }));
    await api().post(`/api/v1/loans/${c.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan' });
    const s = (await borrowerStatement(owner, borrower.id)).body.data.statement;
    expect(s.loans).toHaveLength(2); // cancelled left out
    const add = (f) => s.loans.reduce((t, p) => t + paise(f(p)), 0);
    expect(paise(s.totals.loanAmount)).toBe(add((p) => p.loan.principal));
    expect(paise(s.totals.received)).toBe(add((p) => p.received.amount));
    expect(paise(s.totals.totalLeft)).toBe(add((p) => p.loan.totalOutstanding));
    expect(paise(s.totals.penaltyLeft)).toBe(add((p) => p.loan.penaltyLeft));
    expect(s.totals.openLoans).toBe(2);
  }, 180000);

  test('bad scope → 400; a cancelled loan still has its own statement', async () => {
    const { owner, borrower } = await setup();
    expect((await borrowerStatement(owner, borrower.id, '?scope=closed')).status).toBe(400);
    const loan = await create(owner, loanA(borrower.id));
    await api().post(`/api/v1/loans/${loan.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan' });
    const s = (await loanStatement(owner, loan.id)).body.data.statement;
    expect(s.loan.status).toBe('cancelled');
  });
});
