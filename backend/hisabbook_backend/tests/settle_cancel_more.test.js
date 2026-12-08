/**
 * Module 7 (settle / cancel) — deeper checks on top of settle_cancel.test.js:
 * quote = what settling takes, settle with only penalty left, upfront-interest loans,
 * dates, cancel / settle racing a payment, and the books after each.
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
/** ₹12,000, 12% on the loan, 6 monthly; given 70 days ago (2 kishte late); ₹200 penalty. */
const loanS = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 12000,
  givenOn: addDays(TODAY, -70),
  interest: { mode: 'rate', ratePercent: 12, ratePer: 'loan' },
  emi: { count: 6, frequency: 'monthly' },
  penalty: { amount: 200, graceDays: 0 },
  ...extra,
});
const getLoan = async (o, id) => (await api().get(`/api/v1/loans/${id}`).set(auth(o))).body.data.loan;
const quote = async (o, id, q = '') => api().get(`/api/v1/loans/${id}/settlement${q}`).set(auth(o));
const settle = (o, id, body) => api().post(`/api/v1/loans/${id}/settle`).set(auth(o)).send({ mode: 'cash', ...body });
const pay = (o, id, body) => api().post(`/api/v1/loans/${id}/payments`).set(auth(o)).send({ mode: 'cash', date: TODAY, ...body });
const cancel = (o, id) => api().post(`/api/v1/loans/${id}/cancel`).set(auth(o)).send({ reason: 'Wrong loan typed' });

describe('settle', () => {
  test('the quote is exactly what settling takes, with no discount and with the most', async () => {
    for (const which of ['none', 'max']) {
      const { owner, borrower } = await setup();
      const loan = await createLoan(owner, loanS(borrower.id, { charges: [{ name: 'File', amount: 150 }], chargesCollection: 'separate' }));
      const q = (await quote(owner, loan.id)).body.data.settlement;
      expect(paise(q.total)).toBe(paise(q.charges) + paise(q.penalty) + paise(q.interest) + paise(q.principal));
      expect(q).toMatchObject({ charges: 150, penalty: 400, principal: 12000, interest: 1440 });
      const discount = which === 'max' ? q.maxDiscount : 0;
      const res = await settle(owner, loan.id, { discount });
      expect(res.status).toBe(201);
      expect(paise(res.body.data.payment.amount)).toBe(paise(q.total) - paise(discount));
      const l = await getLoan(owner, loan.id);
      expect(l).toMatchObject({ status: 'closed', totalOutstanding: 0, penaltyLeft: 0, kishteLeft: 0, closedAt: TODAY });
      expect(l.interestSummary.waived).toBe(discount);
    }
  }, 180000);

  test('only penalty left: settling takes just the penalty, no discount possible', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanS(borrower.id));
    const l0 = await getLoan(owner, loan.id);
    expect((await pay(owner, loan.id, { amount: l0.kishteLeft })).status).toBe(201);
    const q = (await quote(owner, loan.id)).body.data.settlement;
    expect(q).toMatchObject({ penalty: 400, interest: 0, principal: 0, total: 400, maxDiscount: 0 });
    expect((await settle(owner, loan.id, { discount: 1 })).status).toBe(400);
    const res = await settle(owner, loan.id, { discount: 0 });
    expect(res.status).toBe(201);
    expect(res.body.data.payment.amount).toBe(400);
    expect((await getLoan(owner, loan.id)).status).toBe('closed');
  });

  test('upfront interest was taken at the start: nothing more to let go', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanS(borrower.id, { upfrontInterest: true, penalty: { amount: 0 } }));
    const q = (await quote(owner, loan.id)).body.data.settlement;
    expect(q).toMatchObject({ interest: 0, maxDiscount: 0, principal: 12000, total: 12000 });
  });

  test('dates: future → 400; before the last payment → 400; a back date after it is fine', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanS(borrower.id));
    await pay(owner, loan.id, { amount: 100, date: addDays(TODAY, -5) });
    expect((await quote(owner, loan.id, `?date=${addDays(TODAY, 1)}`)).status).toBe(400);
    expect((await quote(owner, loan.id, `?date=${addDays(TODAY, -6)}`)).status).toBe(400);
    expect((await settle(owner, loan.id, { date: addDays(TODAY, -6) })).status).toBe(400);
    const back = await settle(owner, loan.id, { date: addDays(TODAY, -2) });
    expect(back.status).toBe(201);
    expect(back.body.data.payment.date).toBe(addDays(TODAY, -2));
  });

  test('settle and a payment at the same moment: never more than was owed, books balance', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanS(borrower.id));
    const q = (await quote(owner, loan.id)).body.data.settlement;
    await Promise.all([settle(owner, loan.id, {}), pay(owner, loan.id, { amount: 1000 })]);
    const live = await Transaction.find({ loanId: loan.id, type: 'payment', reversedAt: null }).lean();
    const taken = live.reduce((s, t) => s + t.amountPaise, 0);
    expect(taken).toBeLessThanOrEqual(paise(q.total));
    const l = await getLoan(owner, loan.id);
    expect(paise(l.totalOutstanding)).toBe(paise(q.total) - taken);
  });
});

describe('cancel', () => {
  test('cancel and a payment at the same moment: never "cancelled with money paid"', async () => {
    for (let i = 0; i < 5; i += 1) {
      const { owner, borrower } = await setup();
      const loan = await createLoan(owner, loanS(borrower.id));
      await Promise.all([cancel(owner, loan.id), pay(owner, loan.id, { amount: 500 })]);
      const l = await getLoan(owner, loan.id);
      const paid = await Transaction.countDocuments({ loanId: loan.id, type: 'payment', reversedAt: null });
      if (l.status === 'cancelled') expect(paid).toBe(0);
      else expect(paid).toBe(1);
    }
  }, 180000);

  test('a cancelled loan leaves the borrower and dashboard totals', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanS(borrower.id));
    await cancel(owner, loan.id);
    const b = (await api().get(`/api/v1/borrowers/${borrower.id}`).set(auth(owner))).body.data.borrower;
    expect(b.loans).toMatchObject({ activeCount: 0, totalOutstanding: 0 });
    const d = (await api().get('/api/v1/dashboard').set(auth(owner))).body.data.dashboard;
    expect(d.loanBook.total).toBe(0);
    expect(d.activeLoans).toBe(0);
  });

  test('the history keeps the money given and the cancel, with the reason', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanS(borrower.id));
    await cancel(owner, loan.id);
    const items = (await api().get(`/api/v1/loans/${loan.id}/transactions`).set(auth(owner))).body.data.items;
    expect(items.map((t) => t.type)).toEqual(['loan_cancelled', 'disbursal']);
    expect(items[0]).toMatchObject({ reason: 'Wrong loan typed', amount: 12000 });
  });
});
