/**
 * Step 10 — Portfolio at Risk (tracker 3.10, P11: balance = what the borrower still owes).
 * Daily loans: kisht 1 is due the day after the loan date, so a loan given D days ago is
 * D − 1 days late. Dates are relative to today so the tests never go stale.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (owner) => ({ Authorization: owner.auth });
const par = async (owner, query = '') => {
  const res = await api().get(`/api/v1/reports/par${query}`).set(auth(owner));
  expect(res.status).toBe(200);
  return res.body.data.par;
};
const create = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
/** Daily loan, 10% on the loan, 10 kishte, `daysLate` days late today (−1 = given today). */
const daily = (borrowerId, principal, daysLate) => ({
  kind: 'emi',
  borrowerId,
  principal,
  givenOn: addDays(TODAY, -(daysLate + 1)),
  interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' },
  emi: { count: 10, frequency: 'daily' },
});

async function setup() {
  const owner = await registerOwner();
  const names = ['Ramesh', 'Suresh', 'Mahesh', 'Dinesh'];
  const borrowers = [];
  for (const name of names) borrowers.push(await createBorrower(owner, { name }));
  return { owner, borrowers };
}

/** Section 3.10 example: 4 : 3 : 2 : 1, late 0 / 10 / 45 / 100 days. */
async function exampleBook(owner, borrowers) {
  return {
    l1: await create(owner, daily(borrowers[0].id, 400000, -1)),
    l2: await create(owner, daily(borrowers[1].id, 300000, 10)),
    l3: await create(owner, daily(borrowers[2].id, 200000, 45)),
    l4: await create(owner, daily(borrowers[3].id, 100000, 100)),
  };
}

describe('GET /reports/par', () => {
  test('needs login; bad bucket → 400; no open loans → all 0%, no divide by zero (edge 31)', async () => {
    expect((await api().get('/api/v1/reports/par')).status).toBe(401);
    const { owner } = await setup();
    expect((await api().get('/api/v1/reports/par?bucket=7-9').set(auth(owner))).status).toBe(400);
    const p = await par(owner);
    expect(p.loanBook).toEqual({ amount: 0, count: 0 });
    expect(p.par).toEqual([
      { days: 1, count: 0, amount: 0, percent: 0 },
      { days: 30, count: 0, amount: 0, percent: 0 },
      { days: 90, count: 0, amount: 0, percent: 0 },
    ]);
    expect(p.buckets.map((b) => b.key)).toEqual(['current', '1-30', '31-60', '61-90', '91-180', '180+']);
    expect(p.buckets.every((b) => b.percent === 0 && b.count === 0)).toBe(true);
    expect(p.items).toEqual([]);
  });

  test('section 3.10 example: PAR 1+ 60%, 30+ 30%, 90+ 10% (whole balance at risk)', async () => {
    const { owner, borrowers } = await setup();
    await exampleBook(owner, borrowers);
    const p = await par(owner);
    expect(p.loanBook).toEqual({ amount: 1100000, count: 4 }); // principal + interest still owed
    expect(p.par).toEqual([
      { days: 1, count: 3, amount: 660000, percent: 60 },
      { days: 30, count: 2, amount: 330000, percent: 30 },
      { days: 90, count: 1, amount: 110000, percent: 10 },
    ]);
    const byKey = Object.fromEntries(p.buckets.map((b) => [b.key, b]));
    expect(byKey.current).toMatchObject({ count: 1, balance: 440000, percent: 40, overdueAmount: 0 });
    expect(byKey['1-30']).toMatchObject({ count: 1, balance: 330000, percent: 30, overdueAmount: 330000 });
    expect(byKey['31-60']).toMatchObject({ count: 1, balance: 220000, percent: 20 });
    expect(byKey['61-90']).toMatchObject({ count: 0, balance: 0, percent: 0 });
    expect(byKey['91-180']).toMatchObject({ count: 1, balance: 110000, percent: 10 });
  });

  test('list: late loans, most days first; bucket and search narrow only the list', async () => {
    const { owner, borrowers } = await setup();
    const { l1, l2, l3, l4 } = await exampleBook(owner, borrowers);
    let p = await par(owner);
    expect(p.items.map((i) => [i.loan.id, i.days, i.bucket])).toEqual([
      [l4.id, 100, '91-180'], [l3.id, 45, '31-60'], [l2.id, 10, '1-30'],
    ]);
    expect(p.items[0]).toMatchObject({ balance: 110000, overdueAmount: 110000 });

    p = await par(owner, '?bucket=current');
    expect(p.bucket).toBe('current');
    expect(p.items.map((i) => i.loan.id)).toEqual([l1.id]);
    expect(p.par[0].percent).toBe(60); // totals unchanged

    p = await par(owner, '?search=mahesh');
    expect(p.items.map((i) => i.loan.id)).toEqual([l3.id]);
    p = await par(owner, `?search=${l2.loanNumber}`);
    expect(p.items.map((i) => i.loan.id)).toEqual([l2.id]);
  });

  test('due today is not late; one day after it is PAR 1+ (edge 32)', async () => {
    const { owner, borrowers } = await setup();
    await create(owner, daily(borrowers[0].id, 10000, 0)); // kisht 1 due today
    let p = await par(owner);
    expect(p.par[0]).toMatchObject({ count: 0, percent: 0 });
    await create(owner, daily(borrowers[1].id, 10000, 1));
    p = await par(owner);
    expect(p.par[0]).toMatchObject({ count: 1, percent: 50 });
    expect(p.items[0].days).toBe(1);
  });

  test('part-paid old kisht keeps the loan late from that kisht (edge 33)', async () => {
    const { owner, borrowers } = await setup();
    const loan = await create(owner, daily(borrowers[0].id, 10000, 4)); // kishte 1–4 late
    const pay = await api().post(`/api/v1/loans/${loan.id}/payments`).set(auth(owner))
      .send({ mode: 'cash', amount: 1500 }); // kisht 1 + part of kisht 2
    expect(pay.status).toBe(201);
    const p = await par(owner);
    expect(p.items[0].days).toBe(3); // from kisht 2
    expect(p.loanBook.amount).toBe(9500);
    expect(p.par[0].percent).toBe(100);
  });

  test('penalty is part of the balance; paid-up loans leave the risk', async () => {
    const { owner, borrowers } = await setup();
    const late = await create(owner, {
      ...daily(borrowers[0].id, 10000, 2), penalty: { amount: 50, graceDays: 0 },
    });
    await create(owner, daily(borrowers[1].id, 10000, -1));
    let p = await par(owner);
    expect(p.loanBook.amount).toBe(11000 + 11100); // 2 kishte late × ₹50
    expect(p.par[0].amount).toBe(11100);
    expect(p.par[0].percent).toBe(50.2); // one decimal

    await api().post(`/api/v1/loans/${late.id}/payments`).set(auth(owner)).send({ mode: 'cash', amount: 2300 });
    p = await par(owner);
    expect(p.par[0]).toMatchObject({ count: 0, percent: 0 });
  });

  test('closed and cancelled loans never count (edge 30); other lenders neither (34)', async () => {
    const { owner, borrowers } = await setup();
    const closed = await create(owner, daily(borrowers[0].id, 10000, 20));
    await api().post(`/api/v1/loans/${closed.id}/settle`).set(auth(owner)).send({ mode: 'cash' });
    const wrong = await create(owner, daily(borrowers[1].id, 10000, 20));
    await api().post(`/api/v1/loans/${wrong.id}/cancel`).set(auth(owner)).send({ reason: 'Typo' });
    await create(owner, daily(borrowers[2].id, 10000, 5));
    const p = await par(owner);
    expect(p.loanBook).toEqual({ amount: 11000, count: 1 });

    const other = await registerOwner();
    expect((await par(other)).loanBook).toEqual({ amount: 0, count: 0 });
  });

  test('180+ bucket', async () => {
    const { owner, borrowers } = await setup();
    await create(owner, daily(borrowers[0].id, 10000, 200));
    const p = await par(owner);
    expect(p.buckets.find((b) => b.key === '180+')).toMatchObject({ count: 1, percent: 100 });
    expect(p.items[0]).toMatchObject({ days: 200, bucket: '180+' });
  });
});
