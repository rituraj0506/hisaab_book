/**
 * Client requirements 18 Dec 2026 (trackers/working_on/CLIENT_REQ_REPORT_FILTERS_TRACKER.md):
 *  - R3 expected repayments: show=all|paid|unpaid (D5: part-paid counts as unpaid).
 *  - R1 overdue / interest / penalty: optional from + to (D1, D2); none = all time (D3).
 *  - R1 profit: optional from + to, month rows inside the range (D4).
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const auth = (owner) => ({ Authorization: owner.auth });
const get = (owner, path) => api().get(`/api/v1/reports${path}`).set(auth(owner));
const ok = async (owner, path, key = 'statement') => {
  const res = await get(owner, path);
  expect(res.status).toBe(200);
  return res.body.data[key];
};
const create = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const pay = async (owner, id, amount, date) => {
  const res = await api().post(`/api/v1/loans/${id}/payments`).set(auth(owner)).send({ mode: 'cash', amount, date });
  if (res.status !== 201) throw new Error(`pay ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.payment;
};

/** ₹1,00,000, 18% on the loan, 12 monthly EMIs of ₹9,833.33 from 10 Feb 2025. */
const emiLoan = (borrowerId, extra = {}) => ({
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
  const loan = await create(owner, emiLoan(sandeep.id));
  await pay(owner, loan.id, 9833.33, '2025-02-10'); // EMI 1 in full
  await pay(owner, loan.id, 5000, '2025-03-10'); // part of EMI 2
  return { owner, sandeep, loan };
}

const RANGE = '?type=expected&from=2025-02-01&to=2025-04-30';
const keys = (s) => s.rows.map((r) => [r.kishtNo, r.left]);

describe('R3 expected repayments: paid / unpaid', () => {
  test('no show = all rows (an old app gets the old report)', async () => {
    const { owner } = await setup();
    const s = await ok(owner, `/statement${RANGE}`);
    expect(keys(s)).toEqual([[1, 0], [2, 4833.33], [3, 9833.33]]);
    expect(s.show).toBe('all');
  });

  test('paid = nothing left; totals follow the rows', async () => {
    const { owner } = await setup();
    const s = await ok(owner, `/statement${RANGE}&show=paid`);
    expect(keys(s)).toEqual([[1, 0]]);
    expect(s.totals).toEqual({ due: 9833.33, paid: 9833.33, left: 0 });
    expect(s.show).toBe('paid');
  });

  test('unpaid = something left, part-paid included; totals follow the rows', async () => {
    const { owner } = await setup();
    const s = await ok(owner, `/statement${RANGE}&show=unpaid`);
    expect(keys(s)).toEqual([[2, 4833.33], [3, 9833.33]]);
    expect(s.totals).toEqual({ due: 19666.66, paid: 5000, left: 14666.66 });
  });

  test('a closed (settled) loan counts as paid', async () => {
    const owner = await registerOwner();
    const amit = await createBorrower(owner, { name: 'Amit' });
    const loan = await create(owner, emiLoan(amit.id));
    await api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner)).send({ mode: 'cash', date: '2025-01-20' });
    expect((await ok(owner, `/statement${RANGE}&show=paid`)).rows).toHaveLength(3);
    expect((await ok(owner, `/statement${RANGE}&show=unpaid`)).rows).toHaveLength(0);
  });

  test('a bad show value is 400', async () => {
    const { owner } = await setup();
    expect((await get(owner, `/statement${RANGE}&show=half`)).status).toBe(400);
  });
});

const PENALTY_RULE = { penalty: { amount: 500, graceDays: 0 } };
const byajLoan = (borrowerId, extra = {}) => ({
  kind: 'byaj', borrowerId, principal: 30000, givenOn: '2025-01-01',
  interest: { ratePercent: 2, ratePer: 'month', method: 'reducing' },
  ...extra,
});
const FEB_APR = '&from=2025-02-01&to=2025-04-30';

describe('R1 overdue with dates: late EMIs due in the range', () => {
  test('only EMIs due in the range; days late from the oldest of them', async () => {
    const owner = await registerOwner();
    const sandeep = await createBorrower(owner, { name: 'Sandeep' });
    const loan = await create(owner, emiLoan(sandeep.id)); // 12 EMIs Feb 2025 – Jan 2026, all late
    const all = await ok(owner, '/statement?type=overdue');
    expect(all.rows[0]).toMatchObject({ lateCount: 12 });
    expect(all.from).toBeNull();

    const s = await ok(owner, `/statement?type=overdue${FEB_APR}`);
    expect(s).toMatchObject({ from: '2025-02-01', to: '2025-04-30' });
    expect(s.rows).toHaveLength(1);
    expect(s.rows[0]).toMatchObject({ lateCount: 3, overdue: 29499.99, lateSince: '2025-02-10', loanNumber: loan.loanNumber });
    expect(s.rows[0].days).toBe(all.rows[0].days); // same oldest EMI
    expect(s.rows[0].balance).toBe(all.rows[0].balance); // the loan's whole balance
    expect(s.totals).toMatchObject({ count: 1, overdue: 29499.99 });

    await pay(owner, loan.id, 9833.33, '2025-02-10');
    const after = await ok(owner, `/statement?type=overdue${FEB_APR}`);
    expect(after.rows[0]).toMatchObject({ lateCount: 2, overdue: 19666.66, lateSince: '2025-03-10' });
    expect(after.rows[0].days).toBeLessThan(s.rows[0].days);
  });

  test('a range with nothing late gives no rows', async () => {
    const owner = await registerOwner();
    const sandeep = await createBorrower(owner, { name: 'Sandeep' });
    await create(owner, emiLoan(sandeep.id));
    expect((await ok(owner, '/statement?type=overdue&from=2026-03-01&to=2026-03-31')).rows).toEqual([]);
  });

  test('from and to go together, at most one year', async () => {
    const owner = await registerOwner();
    expect((await get(owner, '/statement?type=overdue&from=2025-01-01')).status).toBe(400);
    expect((await get(owner, '/statement?type=interest&to=2025-01-01')).status).toBe(400);
    expect((await get(owner, '/statement?type=penalty&from=2024-01-01&to=2025-06-01')).status).toBe(400);
    expect((await get(owner, '/statement?type=overdue&from=2025-03-01&to=2025-02-01')).status).toBe(400);
  });
});

describe('R1 interest / penalty with dates: EMIs due in the range', () => {
  test('interest of EMIs due in the range; loans with none in it are left out', async () => {
    const owner = await registerOwner();
    const sandeep = await createBorrower(owner, { name: 'Sandeep' });
    const amit = await createBorrower(owner, { name: 'Amit' });
    const loan = await create(owner, emiLoan(sandeep.id)); // interest 1,500 an EMI
    await create(owner, emiLoan(amit.id, { givenOn: '2025-06-10' })); // first EMI in July
    await pay(owner, loan.id, 9833.33, '2025-02-10');
    const all = await ok(owner, '/statement?type=interest');
    expect(all.rows).toHaveLength(2);
    const s = await ok(owner, `/statement?type=interest${FEB_APR}`);
    expect(s.rows).toHaveLength(1);
    expect(s.rows[0]).toMatchObject({ borrower: 'Sandeep', total: 4500, paid: 1500, waived: 0, left: 3000 });
    expect(s.totals).toMatchObject({ customers: 1, loans: 1, total: 4500, left: 3000 });
    expect(s).toMatchObject({ from: '2025-02-01', to: '2025-04-30', scope: 'open' });
  });

  test('byaj interest: the months due in the range', async () => {
    const owner = await registerOwner();
    const sandeep = await createBorrower(owner, { name: 'Sandeep' });
    const loan = await create(owner, byajLoan(sandeep.id));
    await pay(owner, loan.id, 620, '2025-02-01'); // Jan byaj
    const s = await ok(owner, '/statement?type=interest&from=2025-02-01&to=2025-03-31');
    expect(s.rows[0]).toMatchObject({ total: 1180, paid: 620, left: 560 }); // 620 + 560
  });

  test('penalty of EMIs due in the range', async () => {
    const owner = await registerOwner();
    const sandeep = await createBorrower(owner, { name: 'Sandeep' });
    await create(owner, emiLoan(sandeep.id, PENALTY_RULE)); // 12 late EMIs, 500 each
    expect((await ok(owner, '/statement?type=penalty')).rows[0]).toMatchObject({ total: 6000 });
    const s = await ok(owner, `/statement?type=penalty${FEB_APR}`);
    expect(s.rows[0]).toMatchObject({ total: 1500, paid: 0, waived: 0, left: 1500 });
  });

  test('byaj penalty: late months due in the range; paid counts against the oldest first', async () => {
    const owner = await registerOwner();
    const sandeep = await createBorrower(owner, { name: 'Sandeep' });
    const loan = await create(owner, byajLoan(sandeep.id, { penalty: { amount: 100, graceDays: 0 } }));
    let s = await ok(owner, `/statement?type=penalty${FEB_APR}`);
    expect(s.rows[0]).toMatchObject({ total: 300, paid: 0, left: 300 });
    const res = await api().post(`/api/v1/loans/${loan.id}/payments`).set(auth(owner))
      .send({ mode: 'cash', amount: 150, purpose: 'penalty' });
    expect(res.status).toBe(201);
    s = await ok(owner, `/statement?type=penalty${FEB_APR}`);
    expect(s.rows[0]).toMatchObject({ total: 300, paid: 150, left: 150 });
    s = await ok(owner, '/statement?type=penalty&from=2025-05-01&to=2025-06-30');
    expect(s.rows[0]).toMatchObject({ total: 200, paid: 0, left: 200 });
  });
});

describe('R1 profit with dates', () => {
  test('month rows inside the range; the first and last month cut to the dates', async () => {
    const { owner } = await setup(); // 9,833.33 on 10 Feb (interest 1,500), 5,000 on 10 Mar
    const k = await ok(owner, '/kamai?from=2025-02-15&to=2025-03-31', 'kamai');
    expect(k.bars.map((b) => [b.key, b.from, b.to])).toEqual([
      ['2025-02', '2025-02-15', '2025-02-28'],
      ['2025-03', '2025-03-01', '2025-03-31'],
    ]);
    expect(k.bars[0].total).toBe(0); // 10 Feb is before the 15th
    expect(k.bars[1].interest).toBeGreaterThan(0);
    expect(k).toMatchObject({ period: 'range', from: '2025-02-15', to: '2025-03-31' });
    expect(k.total.total).toBe(k.bars[1].total);
    const year = await ok(owner, '/kamai?period=month&year=2025', 'kamai');
    expect(year.bars).toHaveLength(12); // the old call still works
  });

  test('from and to go together, at most one year', async () => {
    const owner = await registerOwner();
    expect((await get(owner, '/kamai?from=2025-01-01')).status).toBe(400);
    expect((await get(owner, '/kamai?from=2024-01-01&to=2025-06-01')).status).toBe(400);
    expect((await get(owner, '/kamai?from=2025-03-01&to=2025-02-01')).status).toBe(400);
  });
});

describe('Profit by "Assigned to" (owner, 18 Dec 2026)', () => {
  /** Own loan: interest 1,500 paid. Dealer loan: charges 2,500 kept at payout + interest 1,500 paid. */
  async function book() {
    const owner = await registerOwner();
    const ram = await createBorrower(owner, { name: 'Ram' });
    const own = await create(owner, emiLoan(ram.id));
    const dealer = await create(owner, emiLoan(ram.id, {
      assignedTo: 'Sharma Motors',
      charges: [{ name: 'Processing fee', amount: 2500 }],
    }));
    await pay(owner, own.id, 9833.33, '2025-02-10');
    await pay(owner, dealer.id, 9833.33, '2025-02-10');
    return owner;
  }
  const RANGE_Q = '/kamai?from=2025-01-01&to=2025-03-31';

  test('a dealer: only its loans (payments and charges kept at payout)', async () => {
    const owner = await book();
    const k = await ok(owner, `${RANGE_Q}&assignedTo=sharma%20motors`, 'kamai');
    expect(k.total).toEqual({ interest: 1500, charges: 2500, penalty: 0, total: 4000 });
    expect(k.assignedTo).toBe('sharma motors');
  });

  test('self: only the own loans; all = both; the parts add up', async () => {
    const owner = await book();
    const self = await ok(owner, `${RANGE_Q}&assignedTo=self`, 'kamai');
    expect(self.total).toEqual({ interest: 1500, charges: 0, penalty: 0, total: 1500 });
    const all = await ok(owner, RANGE_Q, 'kamai');
    expect(all.total.total).toBe(5500);
    expect(all.assignedTo).toBeNull();
    const year = await ok(owner, '/kamai?period=month&year=2025&assignedTo=self', 'kamai');
    expect(year.total.total).toBe(1500); // by year too
  });

  test('a dealer with no loans: nothing; another lender\'s dealer never counts', async () => {
    const owner = await book();
    const other = await registerOwner();
    const k = await ok(other, `${RANGE_Q}&assignedTo=Sharma Motors`, 'kamai');
    expect(k.total.total).toBe(0);
    expect((await ok(owner, `${RANGE_Q}&assignedTo=Gupta Auto`, 'kamai')).total.total).toBe(0);
  });
});
