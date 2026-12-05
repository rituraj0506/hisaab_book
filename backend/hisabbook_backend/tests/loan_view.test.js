/**
 * Step 3 — loans list and loan detail: kisht status, progress, overdue, next due,
 * search and counts. Dates are relative to today (India) so the tests never go stale.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays, daysBetween, dueDates, byajInterestPaise } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();

async function setup(name = 'Sandeep') {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name });
  return { owner, borrower };
}

const create = async (owner, body) => {
  const res = await api().post('/api/v1/loans').set('Authorization', owner.auth).send(body);
  if (res.status !== 201) throw new Error(`create failed: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const getLoan = (owner, id) => api().get(`/api/v1/loans/${id}`).set('Authorization', owner.auth);
const list = (owner, query = '') => api().get(`/api/v1/loans${query}`).set('Authorization', owner.auth);

/** Loan A (₹1,00,000, 18% on the loan, 12 monthly) given on `givenOn`. */
const emiLoan = (borrowerId, givenOn, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 100000,
  givenOn,
  interest: { mode: 'rate', ratePercent: 18, ratePer: 'loan' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});

describe('GET /loans/:id — kisht status and progress', () => {
  test('a loan given today: nothing due yet, next is kisht 1', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, emiLoan(borrower.id, TODAY));
    const res = await getLoan(owner, loan.id);

    const l = res.body.data.loan;
    expect(l).toMatchObject({
      asOf: TODAY,
      paidTotal: 0,
      percentRepaid: 0,
      paidCount: 0,
      overdueCount: 0,
      overdueAmount: 0,
      daysOverdue: 0,
      nextDue: { no: 1, dueOn: l.firstDueOn, amount: 9833.33 },
    });
    expect(l.installments.every((k) => k.status === 'upcoming' && k.paid === 0)).toBe(true);
  });

  test('given 70 days ago: the first two kishte are overdue, kisht 3 is next', async () => {
    const { owner, borrower } = await setup();
    const given = addDays(TODAY, -70);
    const dates = dueDates({ frequency: 'monthly', count: 12, givenOn: given });
    const late = dates.filter((d) => d < TODAY);

    const loan = await create(owner, emiLoan(borrower.id, given));
    const l = (await getLoan(owner, loan.id)).body.data.loan;

    expect(late).toHaveLength(2);
    expect(l.overdueCount).toBe(2);
    expect(l.overdueAmount).toBe(19666.66);
    expect(l.daysOverdue).toBe(daysBetween(late[0], TODAY));
    expect(l.nextDue).toEqual({ no: 3, dueOn: dates[2], amount: 9833.33 });
    expect(l.installments.slice(0, 2).map((k) => k.status)).toEqual(['overdue', 'overdue']);
    expect(l.installments[2].status).toBe('upcoming');
  });

  test('a kisht due today is "due", not overdue (late from tomorrow)', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, emiLoan(borrower.id, addDays(TODAY, -7), {
      emi: { count: 4, frequency: 'weekly' },
    }));
    const l = (await getLoan(owner, loan.id)).body.data.loan;
    expect(l.installments[0]).toMatchObject({ dueOn: TODAY, status: 'due' });
    expect(l.overdueCount).toBe(0);
    expect(l.daysOverdue).toBe(0);
    expect(l.nextDue.no).toBe(1);
  });

  test('one-time loan past its due date is overdue with the full amount', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, {
      kind: 'one_time',
      borrowerId: borrower.id,
      principal: 50000,
      givenOn: addDays(TODAY, -100),
      dueOn: addDays(TODAY, -10),
      interest: { mode: 'none' },
    });
    const l = (await getLoan(owner, loan.id)).body.data.loan;
    expect(l).toMatchObject({ overdueCount: 1, overdueAmount: 50000, daysOverdue: 10, nextDue: null });
  });

  test('byaj loan 70 days old: two months of byaj are late', async () => {
    const { owner, borrower } = await setup();
    const given = addDays(TODAY, -70);
    const loan = await create(owner, {
      kind: 'byaj', borrowerId: borrower.id, principal: 50000, givenOn: given, interest: { ratePercent: 2 },
    });
    const l = (await getLoan(owner, loan.id)).body.data.loan;

    const dates = dueDates({ frequency: 'monthly', count: 3, givenOn: given });
    const expected = byajInterestPaise({
      basePaise: 5000000, rateBps: 200, ratePeriod: 'month', days: daysBetween(given, dates[1]),
    }) / 100;
    expect(l.overdueCount).toBe(2);
    expect(l.overdueAmount).toBe(expected);
    expect(l.daysOverdue).toBe(daysBetween(dates[0], TODAY));
    expect(l.nextDue).toEqual({ no: null, dueOn: dates[2], amount: 1000 });
    expect(l.percentRepaid).toBe(0);
  });

  test('byaj loan given today has nothing late', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, {
      kind: 'byaj', borrowerId: borrower.id, principal: 50000, givenOn: TODAY, interest: { ratePercent: 2 },
    });
    const l = (await getLoan(owner, loan.id)).body.data.loan;
    expect(l).toMatchObject({ overdueCount: 0, overdueAmount: 0, daysOverdue: 0 });
  });
});

describe('GET /loans — list, search, counts', () => {
  async function three() {
    const owner = await registerOwner();
    const sandeep = await createBorrower(owner, { name: 'Sandeep Kumar', mobile: '9811111111' });
    const ashish = await createBorrower(owner, { name: 'Ashish (Shamli)', mobile: '9822222222' });
    await create(owner, emiLoan(sandeep.id, TODAY));
    await create(owner, emiLoan(ashish.id, addDays(TODAY, -70), { loanNumber: 'Gold/7' }));
    await create(owner, {
      kind: 'byaj', borrowerId: ashish.id, principal: 20000, givenOn: TODAY, interest: { ratePercent: 2 },
    });
    return { owner, sandeep, ashish };
  }

  test('list items carry progress but not the schedule', async () => {
    const { owner } = await three();
    const items = (await list(owner)).body.data.items;
    expect(items).toHaveLength(3);
    const late = items.find((i) => i.loanNumber === 'Gold/7');
    expect(late).toMatchObject({ overdueCount: 2, borrower: { name: 'Ashish (Shamli)' } });
    expect(late.installments).toBeUndefined();
    expect(late.nextDue.no).toBe(3);
  });

  test.each([
    ['part of a name, any case', 'sandeep', 1],
    ['mobile digits', '98222', 2],
    ['loan number', 'gold/', 1],
    ['regex symbols are plain text', 'Ashish (Sh', 2],
    ['no match', 'Ramesh', 0],
  ])('search by %s', async (_name, search, count) => {
    const { owner } = await three();
    const res = await list(owner, `?search=${encodeURIComponent(search)}`);
    expect(res.status).toBe(200);
    expect(res.body.data.items).toHaveLength(count);
  });

  test("search never finds another lender's loans", async () => {
    await three();
    const other = await registerOwner();
    const b = await createBorrower(other, { name: 'Sandeep Other' });
    await create(other, emiLoan(b.id, TODAY));
    const items = (await list(other, '?search=sandeep')).body.data.items;
    expect(items).toHaveLength(1);
    expect(items[0].borrower.name).toBe('Sandeep Other');
  });

  test('search works with paging', async () => {
    const { owner, sandeep } = await three();
    await create(owner, emiLoan(sandeep.id, TODAY));
    const first = (await list(owner, '?search=sandeep&limit=1')).body.data;
    expect(first.items).toHaveLength(1);
    const second = (await list(owner, `?search=sandeep&limit=1&cursor=${first.nextCursor}`)).body.data;
    expect(second.items).toHaveLength(1);
    expect(second.items[0].id).not.toBe(first.items[0].id);
    expect(second.nextCursor).toBeNull();
  });

  test('GET /loans/counts: per status, only my loans', async () => {
    const { owner } = await three();
    const other = await registerOwner();
    const res = await api().get('/api/v1/loans/counts').set('Authorization', owner.auth);
    expect(res.status).toBe(200);
    expect(res.body.data.counts).toEqual({ active: 3, closed: 0, cancelled: 0 });
    const none = await api().get('/api/v1/loans/counts').set('Authorization', other.auth);
    expect(none.body.data.counts).toEqual({ active: 0, closed: 0, cancelled: 0 });
  });

  test('search longer than 100 characters → 400', async () => {
    const { owner } = await three();
    const res = await list(owner, `?search=${'a'.repeat(101)}`);
    expect(res.status).toBe(400);
  });
});
