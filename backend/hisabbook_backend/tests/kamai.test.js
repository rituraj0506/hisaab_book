/**
 * Step 9 — Kamai (revenue / profit), tracker 3.9: cash basis, principal never kamai.
 * Most loans are dated in 2025 so the month numbers never move; the "expected" test uses today.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addMonths, byajAccruedPaise, byajDueDates } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const THIS_YEAR = Number(TODAY.slice(0, 4));
const auth = (owner) => ({ Authorization: owner.auth });
const kamai = async (owner, query = '') => {
  const res = await api().get(`/api/v1/reports/kamai${query}`).set(auth(owner));
  expect(res.status).toBe(200);
  return res.body.data.kamai;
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
const month = (k, ym) => k.bars.find((b) => b.key === ym);
const parts = (b) => ({ interest: b.interest, charges: b.charges, penalty: b.penalty, total: b.total });

/** Loan A: ₹1,00,000, 18% on the loan, 12 monthly kishte of ₹9,833.33 (interest 1,500 each). */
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

describe('GET /reports/kamai', () => {
  test('needs login; bad period → 400; nothing yet → 12 empty months of this year', async () => {
    expect((await api().get('/api/v1/reports/kamai')).status).toBe(401);
    const { owner } = await setup();
    expect((await api().get('/api/v1/reports/kamai?period=week').set(auth(owner))).status).toBe(400);
    const k = await kamai(owner);
    expect(k).toMatchObject({ asOf: TODAY, period: 'month', year: THIS_YEAR, years: { first: THIS_YEAR, last: THIS_YEAR } });
    expect(k.bars.map((b) => b.label)).toEqual(['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec']);
    expect(k.total).toEqual({ interest: 0, charges: 0, penalty: 0, total: 0 });
    expect(k.bars.filter((b) => b.current)).toHaveLength(1);
    expect(month(k, TODAY.slice(0, 7))).toMatchObject({ current: true, expected: 0 });
  });

  test('fee at payout in the loan month; interest when kishte are paid; principal never (3.9 example)', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, {
      charges: [{ name: 'Processing fee', amount: 2500 }],
      penalty: { amount: 500, graceDays: 0 },
    }));
    await pay(owner, loan.id, 9833.33, '2025-02-10'); // kisht 1 on time
    await pay(owner, loan.id, 9833.33, '2025-03-10'); // kisht 2 on time
    await pay(owner, loan.id, 9833.33, '2025-04-20'); // kisht 3, 10 days late: + ₹500 penalty …
    await pay(owner, loan.id, 500, '2025-04-20', 'penalty'); // … paid on its own (owner, 6 Dec 2026)

    const k = await kamai(owner, '?year=2025');
    expect(k.year).toBe(2025);
    expect(parts(month(k, '2025-01'))).toEqual({ interest: 0, charges: 2500, penalty: 0, total: 2500 });
    expect(parts(month(k, '2025-02'))).toEqual({ interest: 1500, charges: 0, penalty: 0, total: 1500 });
    expect(parts(month(k, '2025-03'))).toEqual({ interest: 1500, charges: 0, penalty: 0, total: 1500 });
    expect(parts(month(k, '2025-04'))).toEqual({ interest: 1500, charges: 0, penalty: 500, total: 2000 });
    expect(k.total).toEqual({ interest: 4500, charges: 2500, penalty: 500, total: 7500 });
    expect(k.bars.every((b) => b.expected === null)).toBe(true); // not this year
    expect(k.years.first).toBe(2025);
  });

  test('one kisht paid across two months: interest counted where each part came in (edge 28)', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id));
    await pay(owner, loan.id, 1000, '2025-02-10');
    await pay(owner, loan.id, 8833.33, '2025-03-05');
    const k = await kamai(owner, '?year=2025');
    expect(month(k, '2025-02').interest).toBe(1000);
    expect(month(k, '2025-03').interest).toBe(500);
  });

  test('undo takes the kamai out of that month (edge 29)', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id));
    const p = await pay(owner, loan.id, 9833.33, '2025-02-10');
    expect(month(await kamai(owner, '?year=2025'), '2025-02').total).toBe(1500);
    const undo = await api()
      .post(`/api/v1/loans/${loan.id}/payments/${p.id}/undo`)
      .set(auth(owner))
      .send({ reason: 'Wrong loan' });
    expect(undo.status).toBe(200);
    expect(month(await kamai(owner, '?year=2025'), '2025-02').total).toBe(0);
  });

  test('upfront interest and separately collected charges', async () => {
    const { owner, borrower } = await setup();
    await create(owner, {
      kind: 'emi',
      borrowerId: borrower.id,
      principal: 10000,
      givenOn: '2025-01-10',
      upfrontInterest: true,
      interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' },
      emi: { count: 10, frequency: 'monthly' },
    });
    const sep = await create(owner, loanA(borrower.id, {
      givenOn: '2025-05-02',
      charges: [{ name: 'File charge', amount: 300 }],
      chargesCollection: 'separate',
    }));
    await pay(owner, sep.id, 300, '2025-06-01'); // charges are taken first (P13)
    const k = await kamai(owner, '?year=2025');
    expect(parts(month(k, '2025-01'))).toEqual({ interest: 1000, charges: 0, penalty: 0, total: 1000 });
    expect(month(k, '2025-05').total).toBe(0); // nothing kept at payout
    expect(month(k, '2025-06').charges).toBe(300);
  });

  test('byaj collected is kamai', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, {
      kind: 'byaj',
      borrowerId: borrower.id,
      principal: 30000,
      givenOn: '2025-01-01',
      interest: { ratePercent: 2, ratePer: 'month', method: 'reducing' },
    });
    await pay(owner, loan.id, 600, '2025-01-31'); // 30 days of byaj
    await pay(owner, loan.id, 10000, '2025-03-02'); // 30 days byaj 600, rest principal
    const k = await kamai(owner, '?year=2025');
    expect(month(k, '2025-01').interest).toBe(600);
    expect(month(k, '2025-03').interest).toBe(600);
    expect(k.total.total).toBe(1200);
  });

  test('cancelled loans never count; settle discount is not kamai (edge 30)', async () => {
    const { owner, borrower } = await setup();
    const wrong = await create(owner, loanA(borrower.id, { charges: [{ name: 'Processing fee', amount: 2500 }] }));
    await api().post(`/api/v1/loans/${wrong.id}/cancel`).set(auth(owner)).send({ reason: 'Typo' });
    const loan = await create(owner, loanA(borrower.id, { givenOn: '2025-02-01' }));
    // Settle on 1 Mar 2025 with all 18,000 interest let go: only principal comes in.
    const res = await api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner))
      .send({ mode: 'cash', date: '2025-03-01', discount: 18000 });
    expect(res.status).toBe(201);
    const k = await kamai(owner, '?year=2025');
    expect(k.total.total).toBe(0);
    expect(k.years.first).toBe(2025); // the settled loan is real
  });

  test('year view: one bar per year from the first loan to this year', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, { charges: [{ name: 'Fee', amount: 2500 }] }));
    await pay(owner, loan.id, 9833.33, '2025-02-10');
    const k = await kamai(owner, '?period=year');
    expect(k.period).toBe('year');
    expect(k.year).toBeNull();
    expect(k.bars[0]).toMatchObject({ key: '2025', interest: 1500, charges: 2500, total: 4000 });
    expect(k.bars.at(-1).key).toBe(String(THIS_YEAR));
    expect(k.bars).toHaveLength(THIS_YEAR - 2025 + 1);
    expect(k.bars.at(-1).current).toBe(true);
  });

  test('this month: expected = kamai so far + interest of kishte due this month still unpaid', async () => {
    const { owner, borrower } = await setup();
    // Given a month ago: kisht 1 (interest 1,500) falls due this month.
    const loan = await create(owner, loanA(borrower.id, { givenOn: addMonths(TODAY, -1) }));
    let bar = month(await kamai(owner), TODAY.slice(0, 7));
    expect(bar).toMatchObject({ current: true, total: 0, expected: 1500 });

    await pay(owner, loan.id, 1000, TODAY); // 1,000 of its interest in
    bar = month(await kamai(owner), TODAY.slice(0, 7));
    expect(bar).toMatchObject({ interest: 1000, total: 1000, expected: 1500 });
    const others = (await kamai(owner)).bars.filter((b) => !b.current);
    expect(others.every((b) => b.expected === null)).toBe(true);
  });

  test('this month, byaj loan: expected = byaj of this month while unpaid', async () => {
    const { owner, borrower } = await setup();
    const givenOn = addMonths(TODAY, -1);
    await create(owner, {
      kind: 'byaj', borrowerId: borrower.id, principal: 30000, givenOn,
      interest: { ratePercent: 2, ratePer: 'month', method: 'reducing' },
    });
    const due = byajDueDates(givenOn, addMonths(TODAY, 1)).find((d) => d.slice(0, 7) === TODAY.slice(0, 7));
    const terms = { startOn: givenOn, principalPaise: 3000000, rateBps: 200, ratePeriod: 'month', flat: false, history: [] };
    const bar = month(await kamai(owner), TODAY.slice(0, 7));
    expect(bar.expected).toBe(byajAccruedPaise(terms, due) / 100);
  });

  test("another lender's kamai is never counted (edge 34)", async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, loanA(borrower.id, { charges: [{ name: 'Fee', amount: 2500 }] }));
    await pay(owner, loan.id, 9833.33, '2025-02-10');
    const other = await registerOwner();
    const k = await kamai(other, '?year=2025');
    expect(k.total.total).toBe(0);
  });
});
