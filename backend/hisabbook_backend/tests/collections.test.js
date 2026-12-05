/**
 * Step 7 — collections: late, due today, coming up, collected today.
 * Dates are relative to today (India) so the tests never go stale.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays, addMonths, byajAccruedPaise, byajDueDates } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (owner) => ({ Authorization: owner.auth });

const create = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set(auth(owner)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const collections = (owner, query = '') => api().get(`/api/v1/collections${query}`).set(auth(owner));
const pay = (owner, id, body) =>
  api().post(`/api/v1/loans/${id}/payments`).set(auth(owner)).send({ mode: 'cash', ...body });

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

/** ₹50,000 byaj at 2% a month, given `monthsAgo` months ago. */
const byajLoan = (borrowerId, monthsAgo) => ({
  kind: 'byaj',
  borrowerId,
  principal: 50000,
  givenOn: addMonths(TODAY, -monthsAgo),
  interest: { ratePercent: 2, ratePer: 'month', method: 'reducing' },
});
const byajTerms = (givenOn) => ({
  startOn: givenOn, principalPaise: 5000000, rateBps: 200, ratePeriod: 'month', flat: false, history: [],
});

async function setup() {
  const owner = await registerOwner();
  const sandeep = await createBorrower(owner, { name: 'Sandeep' });
  const amit = await createBorrower(owner, { name: 'Amit' });
  return { owner, sandeep, amit };
}

// ---------------------------------------------------------------------------
describe('GET /collections', () => {
  test('needs login; nothing open → all zero', async () => {
    expect((await api().get('/api/v1/collections')).status).toBe(401);
    const { owner } = await setup();
    const res = await collections(owner);
    expect(res.status).toBe(200);
    expect(res.body.data).toMatchObject({
      asOf: TODAY,
      view: 'today',
      days: 7,
      upcomingTill: addDays(TODAY, 7),
      summary: {
        today: { count: 0, amount: 0 },
        overdue: { count: 0, amount: 0 },
        upcoming: { count: 0, amount: 0 },
        collectedToday: { count: 0, amount: 0 },
      },
      items: [],
    });
  });

  test('bad view or days → 400', async () => {
    const { owner } = await setup();
    expect((await collections(owner, '?view=later')).status).toBe(400);
    expect((await collections(owner, '?days=0')).status).toBe(400);
    expect((await collections(owner, '?days=32')).status).toBe(400);
  });

  test('daily loan: 2 late, 1 due today, 7 coming up in the next 7 days', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 3));

    const today = (await collections(owner)).body.data;
    expect(today.summary).toMatchObject({
      today: { count: 1, amount: 1100 },
      overdue: { count: 1, amount: 2200 },
      upcoming: { count: 1, amount: 7700 },
    });
    expect(today.items).toHaveLength(1);
    const item = today.items[0];
    expect(item.loan).toMatchObject({ id: loan.id, loanNumber: loan.loanNumber, borrower: { name: 'Sandeep' } });
    expect(item.loan.installments).toBeUndefined(); // list-size loan
    expect(item).toMatchObject({
      overdue: { amount: 2200, count: 2, days: 2 },
      dueToday: { amount: 1100, count: 1 },
      upcoming: { amount: 7700, count: 7, nextDueOn: addDays(TODAY, 1) },
      charges: 0,
      collectNow: 3300, // late + today
    });

    const soon = (await collections(owner, '?view=upcoming&days=3')).body.data;
    expect(soon.summary.upcoming).toEqual({ count: 1, amount: 3300 });
    expect(soon.items[0].upcoming).toEqual({ amount: 3300, count: 3, nextDueOn: addDays(TODAY, 1) });
  });

  test('due today is not late (edge case 32); tomorrow it would be', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, dailyLoan(sandeep.id, 1));
    const data = (await collections(owner)).body.data;
    expect(data.summary.overdue.count).toBe(0);
    expect(data.items[0].overdue).toEqual({ amount: 0, count: 0, days: 0 });
    expect(data.items[0].dueToday.amount).toBe(1100);
    expect((await collections(owner, '?view=overdue')).body.data.items).toEqual([]);
  });

  test('penalty rule is part of the late amount', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, dailyLoan(sandeep.id, 3, { penalty: { amount: 50, graceDays: 0 } }));
    const item = (await collections(owner, '?view=overdue')).body.data.items[0];
    expect(item.overdue).toEqual({ amount: 2300, count: 2, days: 2 }); // 2 × (1,100 + 50)
    expect(item.collectNow).toBe(3400);
  });

  test('pending charges are added to "collect now" (P13: taken first)', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, dailyLoan(sandeep.id, 1, {
      charges: [{ name: 'File charge', amount: 200 }], chargesCollection: 'separate',
    }));
    const item = (await collections(owner)).body.data.items[0];
    expect(item).toMatchObject({ charges: 200, collectNow: 1300 });
  });

  test('a payment moves the loan: late cleared, collected today counted; undo puts it back', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 3));
    const paid = await pay(owner, loan.id, { amount: 3300 });
    expect(paid.status).toBe(201);

    let data = (await collections(owner)).body.data;
    expect(data.summary).toMatchObject({
      today: { count: 0, amount: 0 },
      overdue: { count: 0, amount: 0 },
      collectedToday: { count: 1, amount: 3300 },
    });
    expect(data.items).toEqual([]);

    const undo = await api()
      .post(`/api/v1/loans/${loan.id}/payments/${paid.body.data.payment.id}/undo`)
      .set(auth(owner))
      .send({ reason: 'Wrong amount' });
    expect(undo.status).toBe(200);
    data = (await collections(owner)).body.data;
    expect(data.summary.collectedToday).toEqual({ count: 0, amount: 0 });
    expect(data.summary.overdue.amount).toBe(2200);
  });

  test('advance payment: a kisht already paid is not shown as coming up', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 1));
    await pay(owner, loan.id, { amount: 2200 }); // today's + tomorrow's
    const data = (await collections(owner, '?view=upcoming&days=2')).body.data;
    expect(data.summary.today.count).toBe(0);
    expect(data.items[0].upcoming).toEqual({ amount: 1100, count: 1, nextDueOn: addDays(TODAY, 2) });
  });

  test('one-time loan shows up only in its window', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, {
      kind: 'one_time',
      borrowerId: sandeep.id,
      principal: 10000,
      givenOn: TODAY,
      dueOn: addDays(TODAY, 10),
      interest: { mode: 'amount', amount: 500 },
    });
    expect((await collections(owner, '?view=upcoming')).body.data.items).toEqual([]);
    const later = (await collections(owner, '?view=upcoming&days=10')).body.data.items;
    expect(later[0].upcoming).toEqual({ amount: 10500, count: 1, nextDueOn: addDays(TODAY, 10) });
  });

  test('byaj loan: last month late, this month due today (amounts from the byaj ledger)', async () => {
    const { owner, sandeep } = await setup();
    const body = byajLoan(sandeep.id, 2);
    await create(owner, body);
    const dues = byajDueDates(body.givenOn, TODAY);
    const terms = byajTerms(body.givenOn);
    const item = (await collections(owner, '?view=overdue')).body.data.items[0];
    expect(item.loan.kind).toBe('byaj');
    expect(item.overdue.count).toBe(1);
    expect(item.overdue.amount).toBe(byajAccruedPaise(terms, dues[0]) / 100);
    if (dues.at(-1) === TODAY) {
      // Normal days: the second month's byaj is due today.
      expect(item.dueToday.amount).toBe((byajAccruedPaise(terms, TODAY) - byajAccruedPaise(terms, dues[0])) / 100);
    }
    // Next month's byaj is coming up within 31 days.
    const ahead = (await collections(owner, '?view=upcoming&days=31')).body.data.items[0];
    const next = byajDueDates(body.givenOn, addDays(TODAY, 31)).find((d) => d > TODAY);
    expect(ahead.upcoming.nextDueOn).toBe(next);
    expect(ahead.upcoming.amount).toBeGreaterThan(0);
  });

  test('byaj fully paid up to today: nothing late or due today', async () => {
    const { owner, sandeep } = await setup();
    const body = byajLoan(sandeep.id, 1);
    const loan = await create(owner, body);
    const owed = byajAccruedPaise(byajTerms(body.givenOn), TODAY) / 100;
    expect((await pay(owner, loan.id, { amount: owed })).status).toBe(201);
    const s = (await collections(owner)).body.data.summary;
    expect(s.today.count).toBe(0);
    expect(s.overdue.count).toBe(0);
  });

  test('overdue list: most days late first; search by name, mobile, loan number', async () => {
    const { owner, sandeep, amit } = await setup();
    const a = await create(owner, dailyLoan(sandeep.id, 2)); // 1 day late
    const b = await create(owner, dailyLoan(amit.id, 4)); // 3 days late
    const items = (await collections(owner, '?view=overdue')).body.data.items;
    expect(items.map((i) => i.loan.id)).toEqual([b.id, a.id]);
    expect(items.map((i) => i.overdue.days)).toEqual([3, 1]);

    const byName = (await collections(owner, '?view=overdue&search=sand')).body.data;
    expect(byName.items.map((i) => i.loan.id)).toEqual([a.id]);
    expect(byName.summary.overdue.count).toBe(2); // summary is not narrowed by search
    const byMobile = (await collections(owner, `?view=overdue&search=${amit.mobile.slice(-6)}`)).body.data;
    expect(byMobile.items.map((i) => i.loan.id)).toEqual([b.id]);
    const byNumber = (await collections(owner, `?view=overdue&search=${b.loanNumber.toLowerCase()}`)).body.data;
    expect(byNumber.items.map((i) => i.loan.id)).toEqual([b.id]);
  });

  test('today list is sorted by name', async () => {
    const { owner, sandeep, amit } = await setup();
    await create(owner, dailyLoan(sandeep.id, 1));
    await create(owner, dailyLoan(amit.id, 1));
    const names = (await collections(owner)).body.data.items.map((i) => i.loan.borrower.name);
    expect(names).toEqual(['Amit', 'Sandeep']);
  });

  test('closed and cancelled loans are never listed (edge case 30)', async () => {
    const { owner, sandeep, amit } = await setup();
    const closed = await create(owner, dailyLoan(sandeep.id, 3));
    await api().post(`/api/v1/loans/${closed.id}/settle`).set(auth(owner)).send({ mode: 'cash' });
    const wrong = await create(owner, dailyLoan(amit.id, 3));
    await api().post(`/api/v1/loans/${wrong.id}/cancel`).set(auth(owner)).send({ reason: 'Typo' });
    const s = (await collections(owner)).body.data.summary;
    expect([s.today.count, s.overdue.count, s.upcoming.count]).toEqual([0, 0, 0]);
    expect(s.collectedToday.count).toBe(1); // the settle payment
  });

  test("another lender's loans and payments are never counted (edge case 34)", async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 3));
    await pay(owner, loan.id, { amount: 500 });
    const other = await registerOwner();
    const res = (await collections(other)).body.data;
    expect(res.items).toEqual([]);
    expect(res.summary.overdue.count).toBe(0);
    expect(res.summary.collectedToday.count).toBe(0);
  });
});
