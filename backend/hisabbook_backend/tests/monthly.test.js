/**
 * Graphs page — GET /reports/monthly: one month's money in, split into principal, interest,
 * penalty and charges. Cash basis (payment date), undone payments and other lenders never count.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const THIS_MONTH = TODAY.slice(0, 7);
const auth = (owner) => ({ Authorization: owner.auth });
const monthly = async (owner, month) => {
  const res = await api()
    .get(`/api/v1/reports/monthly${month ? `?month=${month}` : ''}`)
    .set(auth(owner));
  expect(res.status).toBe(200);
  return res.body.data.monthly;
};
const create = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const pay = async (owner, id, amount, date, purpose = 'kisht') => {
  const res = await api().post(`/api/v1/loans/${id}/payments`).set(auth(owner)).send({ mode: 'cash', amount, date, purpose });
  if (res.status !== 201) throw new Error(`pay ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.payment;
};

/** ₹1,00,000, 18% on the loan, 12 monthly kishte of ₹9,833.33 (principal 8,333.33 + interest 1,500). */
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
  const borrower = await createBorrower(owner, { name: 'Sandeep' });
  return { owner, borrower };
}

const ZERO = { principal: 0, interest: 0, penalty: 0, charges: 0, total: 0 };

describe('GET /reports/monthly', () => {
  test('needs login; bad month → 400; nothing yet → this month, all zero', async () => {
    expect((await api().get('/api/v1/reports/monthly')).status).toBe(401);
    const { owner } = await setup();
    for (const bad of ['2025-13', '2025-4', 'abc', '1999-12', '2025-00']) {
      const res = await api().get(`/api/v1/reports/monthly?month=${bad}`).set(auth(owner));
      expect(res.status).toBe(400);
    }
    const m = await monthly(owner);
    expect(m).toMatchObject({
      asOf: TODAY,
      month: THIS_MONTH,
      current: true,
      future: false,
      firstMonth: THIS_MONTH,
      lastMonth: THIS_MONTH,
      collected: ZERO,
      profit: 0,
      payments: 0,
      loans: 0,
    });
  });

  test('splits a month: kisht + penalty paid apart; fee kept at payout is not money in', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, {
      charges: [{ name: 'Processing fee', amount: 2500 }],
      penalty: { amount: 500, graceDays: 0 },
    }));
    await pay(owner, loan.id, 9833.33, '2025-02-10');
    await pay(owner, loan.id, 9833.33, '2025-03-10');
    await pay(owner, loan.id, 9833.33, '2025-04-20'); // kisht 3, late: + ₹500 penalty …
    await pay(owner, loan.id, 500, '2025-04-20', 'penalty'); // … paid on its own

    const apr = await monthly(owner, '2025-04');
    expect(apr).toMatchObject({
      month: '2025-04',
      label: 'Apr 2025',
      from: '2025-04-01',
      to: '2025-04-30',
      current: false,
      future: false,
      firstMonth: '2025-02',
      lastMonth: THIS_MONTH,
      collected: { principal: 8333.33, interest: 1500, penalty: 500, charges: 0, total: 10333.33 },
      profit: 2000,
      payments: 2,
      loans: 1,
    });
    const jan = await monthly(owner, '2025-01');
    expect(jan.collected).toEqual(ZERO); // the ₹2,500 fee was cut from the payout
    expect((await monthly(owner, '2025-02')).collected.total).toBe(9833.33);
  });

  test('charges collected separately count as charges', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, {
      givenOn: '2025-05-02',
      charges: [{ name: 'File charge', amount: 300 }],
      chargesCollection: 'separate',
    }));
    await pay(owner, loan.id, 300, '2025-06-01'); // charges are taken first
    const jun = await monthly(owner, '2025-06');
    expect(jun.collected).toEqual({ principal: 0, interest: 0, penalty: 0, charges: 300, total: 300 });
    expect(jun.profit).toBe(300);
  });

  test('month edges, two loans, undo, and other lenders', async () => {
    const { owner, borrower } = await setup();
    const a = await create(owner, loanA(borrower.id));
    const b = await create(owner, loanA(borrower.id));
    await pay(owner, a.id, 9833.33, '2025-01-31'); // last day of January
    await pay(owner, b.id, 9833.33, '2025-02-01'); // first day of February
    const undone = await pay(owner, b.id, 1000, '2025-02-15');
    const undo = await api()
      .post(`/api/v1/loans/${b.id}/payments/${undone.id}/undo`)
      .set(auth(owner))
      .send({ reason: 'Wrong amount' });
    expect(undo.status).toBe(200);
    await pay(owner, a.id, 1000, '2025-02-20');

    // Someone else's payment in the same month must not show.
    const other = await setup();
    const theirs = await create(other.owner, loanA(other.borrower.id));
    await pay(other.owner, theirs.id, 9833.33, '2025-02-10');

    const jan = await monthly(owner, '2025-01');
    expect(jan.collected.total).toBe(9833.33);
    expect(jan.payments).toBe(1);
    const feb = await monthly(owner, '2025-02');
    expect(feb.collected.total).toBe(10833.33);
    expect(feb.payments).toBe(2);
    expect(feb.loans).toBe(2);
    expect(feb.firstMonth).toBe('2025-01');
    expect(feb.collected.principal + feb.collected.interest + feb.collected.penalty + feb.collected.charges)
      .toBeCloseTo(feb.collected.total, 2);
  });

  test('a future month is empty and marked future', async () => {
    const { owner } = await setup();
    const y = Number(THIS_MONTH.slice(0, 4)) + 1;
    const m = await monthly(owner, `${y}-01`);
    expect(m).toMatchObject({ future: true, current: false, collected: ZERO, label: `Jan ${y}` });
  });
});
