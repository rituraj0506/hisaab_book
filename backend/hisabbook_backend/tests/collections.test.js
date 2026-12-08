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

  test('penalty is shown apart: not in the late amount, not in "collect now" (owner, 6 Dec 2026)', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, dailyLoan(sandeep.id, 3, { penalty: { amount: 50, graceDays: 0 } }));
    const item = (await collections(owner, '?view=overdue')).body.data.items[0];
    expect(item.overdue).toEqual({ amount: 2200, count: 2, days: 2 }); // 2 kishte of 1,100
    expect(item.penalty).toBe(100); // 2 × 50, on its own
    expect(item.collectNow).toBe(3300); // late kishte + today's kisht
    expect(item.loan).toMatchObject({ penaltyLeft: 100, kishteLeft: 11000, totalOutstanding: 11100 });
  });

  test('a loan with only penalty left is not late and not due today', async () => {
    const { owner, sandeep } = await setup();
    const loan = await create(owner, dailyLoan(sandeep.id, 3, { penalty: { amount: 50, graceDays: 0 } }));
    await pay(owner, loan.id, { amount: 11000 }); // every kisht
    const s = (await collections(owner)).body.data.summary;
    expect([s.today.count, s.overdue.count, s.upcoming.count]).toEqual([0, 0, 0]);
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

// ---------------------------------------------------------------------------
describe('GET /collections — paging', () => {
  const NAMES = ['Esha', 'Bina', 'Dev', 'Asha', 'Chetan'];

  async function fiveDueToday() {
    const owner = await registerOwner();
    const ids = {};
    for (const name of NAMES) {
      const b = await createBorrower(owner, { name });
      ids[name] = (await create(owner, dailyLoan(b.id, 1))).id; // due today, not late
    }
    return { owner, ids };
  }

  async function allPages(owner, query, limit) {
    const pages = [];
    let cursor = null;
    do {
      const q = `${query}&limit=${limit}${cursor ? `&cursor=${cursor}` : ''}`;
      const res = await collections(owner, q);
      expect(res.status).toBe(200);
      pages.push(res.body.data);
      cursor = res.body.data.nextCursor;
    } while (cursor && pages.length < 10);
    return pages;
  }

  test('pages of 2: every loan once, in name order; total and summary on every page', async () => {
    const { owner } = await fiveDueToday();
    const pages = await allPages(owner, '?view=today', 2);
    expect(pages.map((p) => p.items.length)).toEqual([2, 2, 1]);
    expect(pages.flatMap((p) => p.items.map((i) => i.loan.borrower.name)))
      .toEqual(['Asha', 'Bina', 'Chetan', 'Dev', 'Esha']);
    expect(pages.every((p) => p.total === 5 && p.summary.today.count === 5)).toBe(true);
    expect(pages.at(-1).nextCursor).toBeNull();
  });

  test('default page size is 30; everything on one page with no next cursor', async () => {
    const { owner } = await fiveDueToday();
    const data = (await collections(owner)).body.data;
    expect(data.items).toHaveLength(5);
    expect(data.nextCursor).toBeNull();
  });

  test('a loan paid between pages: the next page neither repeats nor skips the others', async () => {
    const { owner, ids } = await fiveDueToday();
    const first = (await collections(owner, '?view=today&limit=2')).body.data;
    expect(first.items.map((i) => i.loan.borrower.name)).toEqual(['Asha', 'Bina']);
    // Bina pays (already shown) and Chetan pays (not shown yet).
    await api().post(`/api/v1/loans/${ids.Bina}/payments`).set(auth(owner)).send({ mode: 'cash', amount: 1100 });
    await api().post(`/api/v1/loans/${ids.Chetan}/payments`).set(auth(owner)).send({ mode: 'cash', amount: 1100 });
    const second = (await collections(owner, `?view=today&limit=2&cursor=${first.nextCursor}`)).body.data;
    expect(second.items.map((i) => i.loan.borrower.name)).toEqual(['Dev', 'Esha']);
    expect(second.total).toBe(3);
    expect(second.nextCursor).toBeNull();
  });

  test('late list pages keep "most days late first"', async () => {
    const owner = await registerOwner();
    for (const [name, daysAgo] of [['Aman', 3], ['Bala', 6], ['Chand', 4], ['Daya', 6]]) {
      const b = await createBorrower(owner, { name });
      await create(owner, dailyLoan(b.id, daysAgo));
    }
    const pages = await allPages(owner, '?view=overdue', 3);
    const flat = pages.flatMap((p) => p.items.map((i) => [i.loan.borrower.name, i.overdue.days]));
    expect(flat).toEqual([['Bala', 5], ['Daya', 5], ['Chand', 3], ['Aman', 2]]);
    expect(pages).toHaveLength(2);
  });

  test('search with paging; bad cursor and bad limit → 400', async () => {
    const { owner } = await fiveDueToday();
    const s = (await collections(owner, '?view=today&search=sha&limit=1')).body.data; // Asha, Esha
    expect(s.total).toBe(2);
    expect(s.items.map((i) => i.loan.borrower.name)).toEqual(['Asha']);
    const next = (await collections(owner, `?view=today&search=sha&limit=1&cursor=${s.nextCursor}`)).body.data;
    expect(next.items.map((i) => i.loan.borrower.name)).toEqual(['Esha']);
    expect(next.nextCursor).toBeNull();
    expect((await collections(owner, '?cursor=not-a-cursor')).status).toBe(400);
    expect((await collections(owner, '?limit=0')).status).toBe(400);
    expect((await collections(owner, '?limit=101')).status).toBe(400);
  });
});

// Module 10 (collections) — the numbers agree everywhere.
describe('collections: numbers agree', () => {
  const paise = (r) => Math.round(r * 100);
  const walk = async (owner, view, extra = '') => {
    const items = [];
    let cursor = null;
    do {
      const res = await collections(owner, `?view=${view}&limit=2${extra}${cursor ? `&cursor=${encodeURIComponent(cursor)}` : ''}`);
      expect(res.status).toBe(200);
      items.push(...res.body.data.items);
      cursor = res.body.data.nextCursor;
    } while (cursor);
    return items;
  };

  async function book() {
    const { owner, sandeep, amit } = await setup();
    const c = await createBorrower(owner, { name: 'Chetan' });
    await create(owner, dailyLoan(sandeep.id, 3)); // 2 late, 1 today, 7 coming
    await create(owner, dailyLoan(amit.id, 1)); // 1 today, 9 coming
    await create(owner, dailyLoan(c.id, 6, { penalty: { amount: 50, graceDays: 0 }, charges: [{ name: 'File', amount: 100 }], chargesCollection: 'separate' }));
    await create(owner, dailyLoan(c.id, 0)); // all coming
    return { owner, sandeep, amit, c };
  }

  test('summary = the sum of every page, for each view', async () => {
    const { owner } = await book();
    const s = (await collections(owner)).body.data.summary;
    const late = await walk(owner, 'overdue');
    const today = await walk(owner, 'today');
    const coming = await walk(owner, 'upcoming');
    expect(late).toHaveLength(s.overdue.count);
    expect(today).toHaveLength(s.today.count);
    expect(coming).toHaveLength(s.upcoming.count);
    expect(late.reduce((t, i) => t + paise(i.overdue.amount), 0)).toBe(paise(s.overdue.amount));
    expect(today.reduce((t, i) => t + paise(i.dueToday.amount), 0)).toBe(paise(s.today.amount));
    expect(coming.reduce((t, i) => t + paise(i.upcoming.amount), 0)).toBe(paise(s.upcoming.amount));
  }, 180000);

  test('collect now = late + due today + pending charges (never penalty or coming up)', async () => {
    const { owner } = await book();
    for (const view of ['overdue', 'today']) {
      for (const i of await walk(owner, view)) {
        expect(paise(i.collectNow)).toBe(paise(i.overdue.amount) + paise(i.dueToday.amount) + paise(i.charges));
      }
    }
  }, 180000);

  test('Home shows the same numbers as Collections', async () => {
    const { owner } = await book();
    const s = (await collections(owner)).body.data.summary;
    const d = (await api().get('/api/v1/dashboard').set(auth(owner))).body.data.dashboard;
    expect(d.overdue).toMatchObject({ amount: s.overdue.amount, count: s.overdue.count });
    expect(d.dueToday).toMatchObject({ amount: s.today.amount, count: s.today.count });
    expect(d.upcoming).toMatchObject({ amount: s.upcoming.amount, count: s.upcoming.count });
    expect(d.collectedToday.amount).toBe(s.collectedToday.amount);
  });

  test('coming up in 3 days: a kisht on day 3 is in, day 4 is out; today is never "coming up"', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, dailyLoan(sandeep.id, 0)); // kishte from tomorrow, one a day
    const res = (await collections(owner, '?view=upcoming&days=3')).body.data;
    expect(res.upcomingTill).toBe(addDays(TODAY, 3));
    expect(res.items[0].upcoming).toMatchObject({ count: 3, amount: 3300, nextDueOn: addDays(TODAY, 1) });
  });

  test('collected today: kisht, penalty and settle payments dated today; not back-dated or undone ones', async () => {
    const { owner, sandeep, amit } = await setup();
    const a = await create(owner, dailyLoan(sandeep.id, 5, { penalty: { amount: 50, graceDays: 0 } }));
    const b = await create(owner, dailyLoan(amit.id, 5));
    await pay(owner, a.id, { amount: 1100, date: addDays(TODAY, -1) }); // yesterday's money
    await pay(owner, a.id, { amount: 1100, date: TODAY });
    await pay(owner, a.id, { amount: 50, date: TODAY, purpose: 'penalty' });
    const undone = (await pay(owner, a.id, { amount: 10, date: TODAY })).body.data.payment;
    await api().post(`/api/v1/loans/${a.id}/payments/${undone.id}/undo`).set(auth(owner)).send({ reason: 'Typed wrong' });
    const settled = (await api().post(`/api/v1/loans/${b.id}/settle`).set(auth(owner)).send({ mode: 'cash', date: TODAY })).body.data.payment;
    const s = (await collections(owner)).body.data.summary;
    expect(s.collectedToday).toEqual({ amount: 1150 + settled.amount, count: 3 });
  });
});
