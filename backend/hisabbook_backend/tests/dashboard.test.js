/**
 * Step 8 — Home screen numbers from real data.
 * Dates are relative to today (India) so the tests never go stale.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (owner) => ({ Authorization: owner.auth });
const dashboard = async (owner) => {
  const res = await api().get('/api/v1/dashboard').set(auth(owner));
  expect(res.status).toBe(200);
  return res.body.data.dashboard;
};
const create = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const pay = (owner, id, amount) =>
  api().post(`/api/v1/loans/${id}/payments`).set(auth(owner)).send({ mode: 'cash', amount });

/** ₹10,000 at 10% on the loan, 10 daily kishte of ₹1,100, given `daysAgo` days ago. */
const dailyLoan = (borrowerId, daysAgo, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 10000,
  givenOn: addDays(TODAY, -daysAgo),
  interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' },
  emi: { count: 10, frequency: 'daily' },
  ...extra,
});

async function setup() {
  const owner = await registerOwner();
  const sandeep = await createBorrower(owner, { name: 'Sandeep' });
  const amit = await createBorrower(owner, { name: 'Amit' });
  return { owner, sandeep, amit };
}

describe('GET /dashboard', () => {
  test('needs login; nothing yet → all zero', async () => {
    expect((await api().get('/api/v1/dashboard')).status).toBe(401);
    const { owner } = await setup();
    expect(await dashboard(owner)).toEqual({
      asOf: TODAY,
      loanBook: { total: 0, principal: 0, interest: 0 },
      activeLoans: 0,
      borrowers: { total: 2, withOpenLoans: 0 },
      dueToday: { count: 0, amount: 0 },
      overdue: { count: 0, amount: 0 },
      upcoming: { count: 0, amount: 0, days: 7 },
      collectedToday: { count: 0, amount: 0 },
      collectedThisMonth: { count: 0, amount: 0 },
      givenThisMonth: { count: 0, amount: 0 },
      collectionsWaiting: { count: 0, amount: 0 },
      numberPending: 0,
      recentLoans: [],
    });
  });

  test('the old path /dashboard/summary answers the same', async () => {
    const { owner } = await setup();
    const res = await api().get('/api/v1/dashboard/summary').set(auth(owner));
    expect(res.status).toBe(200);
    expect(res.body.data.dashboard.activeLoans).toBe(0);
  });

  test('one daily loan: loan book, due today, late, next 7 days (same numbers as Collections)', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 3));
    const d = await dashboard(owner);
    expect(d).toMatchObject({
      loanBook: { total: 11000, principal: 10000, interest: 1000 },
      activeLoans: 1,
      borrowers: { total: 2, withOpenLoans: 1 },
      dueToday: { count: 1, amount: 1100 },
      overdue: { count: 1, amount: 2200 },
      upcoming: { count: 1, amount: 7700, days: 7 },
    });
    expect(d.recentLoans.map((l) => l.id)).toEqual([loan.id]);
    expect(d.recentLoans[0]).toMatchObject({ borrower: { name: 'Sandeep' }, overdueAmount: 2200 });
    expect(d.recentLoans[0].installments).toBeUndefined();

    const c = (await api().get('/api/v1/collections').set(auth(owner))).body.data.summary;
    expect([c.today, c.overdue]).toEqual([d.dueToday, d.overdue]);
  });

  test('a payment: money in today and this month, loan book goes down; undo puts it back', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 3));
    const paid = await pay(owner, loan.id, 3300);
    let d = await dashboard(owner);
    expect(d.collectedToday).toEqual({ count: 1, amount: 3300 });
    expect(d.collectedThisMonth).toEqual({ count: 1, amount: 3300 });
    expect(d.loanBook).toEqual({ total: 7700, principal: 7000, interest: 700 });
    expect(d.overdue.count).toBe(0);

    await api()
      .post(`/api/v1/loans/${loan.id}/payments/${paid.body.data.payment.id}/undo`)
      .set(auth(owner))
      .send({ reason: 'Wrong amount' });
    d = await dashboard(owner);
    expect(d.collectedToday).toEqual({ count: 0, amount: 0 });
    expect(d.loanBook.total).toBe(11000);
  });

  test('penalty and pending charges are part of the loan book', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, dailyLoan(sandeep.id, 3, {
      penalty: { amount: 50, graceDays: 0 },
      charges: [{ name: 'File charge', amount: 200 }],
      chargesCollection: 'separate',
    }));
    const d = await dashboard(owner);
    expect(d.loanBook).toEqual({ total: 11300, principal: 10000, interest: 1300 }); // + 2×50 + 200
  });

  test('given this month = money handed over (after charges cut); cancelled loans left out', async () => {
    const { owner, sandeep, amit } = await setup();
    const kept = await create(owner, dailyLoan(sandeep.id, 0, {
      charges: [{ name: 'Processing fee', amount: 500 }],
    }));
    const wrong = await create(owner, dailyLoan(amit.id, 0));
    await api().post(`/api/v1/loans/${wrong.id}/cancel`).set(auth(owner)).send({ reason: 'Typo' });
    const d = await dashboard(owner);
    expect(d.givenThisMonth).toEqual({ count: 1, amount: 9500 });
    expect(d.activeLoans).toBe(1);
    expect(d.borrowers.withOpenLoans).toBe(1);
    // Latest first; the cancelled one is still listed (with its status).
    expect(d.recentLoans.map((l) => [l.id, l.status])).toEqual([[wrong.id, 'cancelled'], [kept.id, 'active']]);
    expect(d.recentLoans[0].totalOutstanding).toBe(0);
  });

  test('settled loan: out of the loan book, its payment counted as money in', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 3));
    await api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner)).send({ mode: 'cash', discount: 1000 });
    const d = await dashboard(owner);
    expect(d.activeLoans).toBe(0);
    expect(d.loanBook.total).toBe(0);
    expect(d.collectedToday).toEqual({ count: 1, amount: 10000 });
  });

  test('only the latest 5 loans are listed', async () => {
    const { owner, sandeep } = await setup();
    const ids = [];
    for (let i = 0; i < 6; i += 1) ids.push((await create(owner, dailyLoan(sandeep.id, 1))).id);
    const d = await dashboard(owner);
    expect(d.recentLoans.map((l) => l.id)).toEqual(ids.slice(1).reverse());
    expect(d.activeLoans).toBe(6);
  });

  test("another lender's data is never counted (edge case 34)", async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 3));
    await pay(owner, loan.id, 500);
    const other = await registerOwner();
    const d = await dashboard(other);
    expect(d).toMatchObject({
      activeLoans: 0,
      borrowers: { total: 0, withOpenLoans: 0 },
      loanBook: { total: 0 },
      collectedToday: { count: 0 },
      givenThisMonth: { count: 0 },
      recentLoans: [],
    });
  });
});

// Module 11 (Home + Graphs) — Home, Graphs and the Profit report agree.
describe('Home, Graphs and Profit agree', () => {
  const paise = (r) => Math.round(r * 100);
  const THIS_MONTH = TODAY.slice(0, 7);
  const monthly = async (owner) =>
    (await api().get(`/api/v1/reports/monthly?month=${THIS_MONTH}`).set(auth(owner))).body.data.monthly;
  const kamaiThisMonth = async (owner) => {
    const k = (await api().get('/api/v1/reports/kamai').set(auth(owner))).body.data.kamai;
    return k.bars.find((b) => b.key === THIS_MONTH);
  };

  async function busyMonth() {
    const { owner, sandeep, amit } = await setup();
    // Given today: upfront interest and a file charge are cut from the payout.
    const a = await create(owner, dailyLoan(sandeep.id, 0, {
      upfrontInterest: true,
      charges: [{ name: 'File', amount: 200 }],
      penalty: { amount: 40, graceDays: 0 },
    }));
    const b = await create(owner, dailyLoan(amit.id, 0, {
      charges: [{ name: 'Visit', amount: 150 }],
      chargesCollection: 'separate',
    }));
    await pay(owner, b.id, 150); // the separate charge
    await pay(owner, b.id, 2200);
    await pay(owner, a.id, 1000);
    await api().post(`/api/v1/loans/${a.id}/settle`).set(auth(owner)).send({ mode: 'cash', date: TODAY });
    return { owner, a, b };
  }

  test('Home "collected this month" = the Graphs pie total', async () => {
    const { owner } = await busyMonth();
    const d = await dashboard(owner);
    const m = await monthly(owner);
    expect(paise(d.collectedThisMonth.amount)).toBe(paise(m.collected.total));
    expect(d.collectedThisMonth.count).toBe(m.payments);
  });

  test('Profit this month = the pie\'s profit + what was cut at payout (upfront interest, charges)', async () => {
    const { owner, a } = await busyMonth();
    const m = await monthly(owner);
    const k = await kamaiThisMonth(owner);
    const cutAtPayout = paise(a.upfrontInterestAmount) + 20000; // ₹200 file charge cut
    expect(paise(k.total)).toBe(paise(m.profit) + cutAtPayout);
  });

  test('loan book = the sum of every open loan; borrowers count only live ones', async () => {
    const { owner, sandeep, amit } = await setup();
    const x = await create(owner, dailyLoan(sandeep.id, 4, { penalty: { amount: 25, graceDays: 0 } }));
    await create(owner, dailyLoan(sandeep.id, 2));
    const gone = await createBorrower(owner, { name: 'Gone' });
    await api().delete(`/api/v1/borrowers/${gone.id}`).set(auth(owner));
    await pay(owner, x.id, 500);
    const list = (await api().get('/api/v1/loans?status=active&limit=50').set(auth(owner))).body.data.items;
    const d = await dashboard(owner);
    expect(paise(d.loanBook.total)).toBe(list.reduce((t, l) => t + paise(l.totalOutstanding), 0));
    expect(paise(d.loanBook.principal) + paise(d.loanBook.interest)).toBe(paise(d.loanBook.total));
    expect(d.activeLoans).toBe(2);
    expect(d.borrowers).toEqual({ total: 2, withOpenLoans: 1 }); // Gone erased; Amit has none
    expect(amit).toBeTruthy();
  });

  test('a cancelled loan in "recent loans" says so; it is not in the loan book', async () => {
    const { owner, sandeep } = await setup();
    const l = await create(owner, dailyLoan(sandeep.id, 0));
    await api().post(`/api/v1/loans/${l.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan' });
    const d = await dashboard(owner);
    expect(d.recentLoans[0]).toMatchObject({ id: l.id, status: 'cancelled', totalOutstanding: 0 });
    expect(d.loanBook.total).toBe(0);
    expect(d.givenThisMonth.amount).toBe(0);
  });
});
