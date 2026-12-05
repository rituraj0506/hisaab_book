/**
 * Step 11 — report rows for the PDFs: expected repayments, collection, lent, overdue.
 * Most loans are dated 2025 so the rows never move; overdue uses today.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (owner) => ({ Authorization: owner.auth });
const statement = (owner, query) => api().get(`/api/v1/reports/statement${query}`).set(auth(owner));
const ok = async (owner, query) => {
  const res = await statement(owner, query);
  expect(res.status).toBe(200);
  return res.body.data.statement;
};
const create = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const pay = async (owner, id, amount, date, mode = 'cash') => {
  const res = await api().post(`/api/v1/loans/${id}/payments`).set(auth(owner)).send({ mode, amount, date });
  if (res.status !== 201) throw new Error(`pay ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.payment;
};

/** Loan A: ₹1,00,000, 18% on the loan, 12 monthly kishte of ₹9,833.33 from 10 Feb 2025. */
const loanA = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 100000,
  givenOn: '2025-01-10',
  interest: { mode: 'rate', ratePercent: 18, ratePer: 'loan' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});

async function setup() {
  const owner = await registerOwner();
  const sandeep = await createBorrower(owner, { name: 'Sandeep' });
  const amit = await createBorrower(owner, { name: 'Amit' });
  return { owner, sandeep, amit };
}

describe('GET /reports/statement — checks', () => {
  test('needs login; type and dates checked', async () => {
    expect((await api().get('/api/v1/reports/statement?type=overdue')).status).toBe(401);
    const { owner } = await setup();
    expect((await statement(owner, '?type=ledger')).status).toBe(400);
    expect((await statement(owner, '?type=collection')).status).toBe(400); // dates needed
    expect((await statement(owner, '?type=collection&from=2025-02-30&to=2025-03-01')).status).toBe(400);
    expect((await statement(owner, '?type=collection&from=2025-03-01&to=2025-02-01')).status).toBe(400);
    expect((await statement(owner, '?type=collection&from=2024-01-01&to=2025-06-01')).status).toBe(400); // > 1 year
    const empty = await ok(owner, '?type=collection&from=2025-01-01&to=2025-12-31');
    expect(empty).toMatchObject({ type: 'collection', from: '2025-01-01', to: '2025-12-31', rows: [] });
    expect(empty.totals).toMatchObject({ amount: 0, count: 0 });
  });
});

describe('expected repayments', () => {
  test('kishte due in the range with paid / left; part payment shows', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, loanA(sandeep.id));
    await pay(owner, loan.id, 9833.33, '2025-02-10'); // kisht 1 in full
    await pay(owner, loan.id, 5000, '2025-03-10'); // part of kisht 2
    const s = await ok(owner, '?type=expected&from=2025-02-01&to=2025-04-30');
    expect(s.rows.map((r) => [r.dueOn, r.kishtNo, r.due, r.paid, r.left])).toEqual([
      ['2025-02-10', 1, 9833.33, 9833.33, 0],
      ['2025-03-10', 2, 9833.33, 5000, 4833.33],
      ['2025-04-10', 3, 9833.33, 0, 9833.33],
    ]);
    expect(s.rows[0]).toMatchObject({ borrower: 'Sandeep', loanNumber: loan.loanNumber, kind: 'emi' });
    expect(s.totals).toEqual({ due: 29499.99, paid: 14833.33, left: 14666.66 });
  });

  test('cancelled loans never show; settled loans show as paid', async () => {
    const { owner, sandeep, amit } = await setup();
    const wrong = await create(owner, loanA(amit.id));
    await api().post(`/api/v1/loans/${wrong.id}/cancel`).set(auth(owner)).send({ reason: 'Typo' });
    const loan = await create(owner, loanA(sandeep.id));
    await api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner))
      .send({ mode: 'cash', date: '2025-01-20' });
    const s = await ok(owner, '?type=expected&from=2025-02-01&to=2025-02-28');
    expect(s.rows).toHaveLength(1);
    expect(s.rows[0]).toMatchObject({ borrower: 'Sandeep', left: 0 });
  });

  test('byaj loan: one row per month with that month\'s byaj', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, {
      kind: 'byaj', borrowerId: sandeep.id, principal: 30000, givenOn: '2025-01-01',
      interest: { ratePercent: 2, ratePer: 'month', method: 'reducing' },
    });
    await pay(owner, loan.id, 620, '2025-02-01'); // Jan byaj: 31 days = 620
    const s = await ok(owner, '?type=expected&from=2025-02-01&to=2025-03-31');
    expect(s.rows.map((r) => [r.dueOn, r.kishtNo, r.due, r.paid, r.left])).toEqual([
      ['2025-02-01', null, 620, 620, 0],
      ['2025-03-01', null, 560, 0, 560], // Feb: 28 days
    ]);
  });
});

describe('collection', () => {
  test('payments in the range with the split, totals by mode; undone ones left out', async () => {
    const { owner, sandeep, amit } = await setup();
    const a = await create(owner, loanA(sandeep.id));
    const b = await create(owner, loanA(amit.id));
    await pay(owner, a.id, 9833.33, '2025-02-10', 'upi');
    await pay(owner, b.id, 1000, '2025-02-12');
    const wrong = await pay(owner, b.id, 500, '2025-02-14');
    await api().post(`/api/v1/loans/${b.id}/payments/${wrong.id}/undo`).set(auth(owner)).send({ reason: 'Typo' });
    await pay(owner, a.id, 100, '2025-03-01'); // outside the range

    const s = await ok(owner, '?type=collection&from=2025-02-01&to=2025-02-28');
    expect(s.rows.map((r) => [r.date, r.borrower, r.mode, r.amount, r.interest, r.principal])).toEqual([
      ['2025-02-10', 'Sandeep', 'upi', 9833.33, 1500, 8333.33],
      ['2025-02-12', 'Amit', 'cash', 1000, 1000, 0],
    ]);
    expect(s.totals).toMatchObject({
      count: 2, amount: 10833.33, interest: 2500, principal: 8333.33, byMode: { upi: 9833.33, cash: 1000 },
    });
  });
});

describe('lent', () => {
  test('loans given in the range: amount, charges and upfront interest kept, money handed over', async () => {
    const { owner, sandeep, amit } = await setup();
    await create(owner, loanA(sandeep.id, { charges: [{ name: 'Processing fee', amount: 2500 }] }));
    await create(owner, {
      kind: 'emi', borrowerId: amit.id, principal: 10000, givenOn: '2025-01-20', upfrontInterest: true,
      interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 10, frequency: 'monthly' },
    });
    const wrong = await create(owner, loanA(amit.id, { givenOn: '2025-01-25' }));
    await api().post(`/api/v1/loans/${wrong.id}/cancel`).set(auth(owner)).send({ reason: 'Typo' });
    await create(owner, loanA(amit.id, { givenOn: '2025-02-01' })); // outside

    const s = await ok(owner, '?type=lent&from=2025-01-01&to=2025-01-31');
    expect(s.rows.map((r) => [r.date, r.borrower, r.principal, r.charges, r.upfrontInterest, r.payout])).toEqual([
      ['2025-01-10', 'Sandeep', 100000, 2500, 0, 97500],
      ['2025-01-20', 'Amit', 10000, 0, 1000, 9000],
    ]);
    expect(s.totals).toEqual({ count: 2, principal: 110000, charges: 2500, upfrontInterest: 1000, payout: 106500 });
  });
});

describe('overdue', () => {
  test('open late loans today, most days first; dates not needed; other lenders never', async () => {
    const { owner, sandeep, amit } = await setup();
    const daily = (borrowerId, daysAgo) => ({
      kind: 'emi', borrowerId, principal: 10000, givenOn: addDays(TODAY, -daysAgo),
      interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 10, frequency: 'daily' },
    });
    await create(owner, daily(sandeep.id, 3)); // 2 days late
    await create(owner, daily(amit.id, 6)); // 5 days late
    await create(owner, daily(amit.id, 0)); // not late
    const s = await ok(owner, '?type=overdue');
    expect(s).toMatchObject({ type: 'overdue', from: null, to: null });
    expect(s.rows.map((r) => [r.borrower, r.days, r.lateCount, r.overdue, r.balance, r.lateSince])).toEqual([
      ['Amit', 5, 5, 5500, 11000, addDays(TODAY, -5)],
      ['Sandeep', 2, 2, 2200, 11000, addDays(TODAY, -2)],
    ]);
    expect(s.totals).toEqual({ count: 2, overdue: 7700, balance: 22000 });

    const other = await registerOwner();
    expect((await ok(other, '?type=overdue')).rows).toEqual([]);
  });
});
