/**
 * Module 4 (loan detail / loans list) — deeper checks on top of loan_view / loan tests:
 * progress after part and full payments, a deleted borrower's loans, other lenders,
 * counts against the list, search by loan number / mobile, paging with filters.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');
const Loan = require('../src/modules/loans/loan.model');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (o) => ({ Authorization: o.auth });
const create = async (o, body) => {
  const res = await api().post('/api/v1/loans').set(auth(o)).send(body);
  if (res.status !== 201) throw new Error(`create ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const getLoan = async (o, id) => (await api().get(`/api/v1/loans/${id}`).set(auth(o))).body.data.loan;
const list = (o, q = '') => api().get(`/api/v1/loans${q}`).set(auth(o));
const pay = async (o, id, amount, date = TODAY) => {
  const res = await api().post(`/api/v1/loans/${id}/payments`).set(auth(o)).send({ mode: 'cash', amount, date });
  if (res.status !== 201) throw new Error(`pay ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data;
};

/** ₹12,000, 12% on the loan, 4 weekly kishte of ₹3,360; given 15 days ago → kishte 1, 2 late. */
const weekly = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 12000,
  givenOn: addDays(TODAY, -15),
  interest: { mode: 'rate', ratePercent: 12, ratePer: 'loan' },
  emi: { count: 4, frequency: 'weekly' },
  ...extra,
});

async function setup(name = 'Sandeep') {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name });
  return { owner, borrower };
}

describe('progress after payments', () => {
  test('part of the oldest late kisht: still late, smaller; numbers add up', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, weekly(borrower.id));
    let l = await getLoan(owner, loan.id);
    expect(l).toMatchObject({ overdueCount: 2, overdueAmount: 6720, paidTotal: 0, percentRepaid: 0, paidCount: 0 });

    await pay(owner, loan.id, 1000);
    l = await getLoan(owner, loan.id);
    expect(l.installments[0]).toMatchObject({ status: 'overdue', paid: 1000, due: 2360 });
    expect(l).toMatchObject({ overdueCount: 2, overdueAmount: 5720, paidTotal: 1000, paidCount: 0 });
    expect(l.daysOverdue).toBe(8); // still counted from kisht 1
    expect(l.percentRepaid).toBe(Math.floor((1000 * 100) / 13440));
    expect(l.kishteLeft).toBe(12440);
  });

  test('clearing the late kishte: no longer late, next is kisht 3', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, weekly(borrower.id));
    await pay(owner, loan.id, 6720);
    const l = await getLoan(owner, loan.id);
    expect(l).toMatchObject({ overdueCount: 0, overdueAmount: 0, daysOverdue: 0, paidCount: 2 });
    expect(l.nextDue).toMatchObject({ no: 3, amount: 3360 });
    expect(l.installments.slice(0, 2).map((k) => k.status)).toEqual(['paid', 'paid']);
  });

  test('paying it all: 100%, closed, nothing next, counts move to closed', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, weekly(borrower.id));
    await pay(owner, loan.id, 13440);
    const l = await getLoan(owner, loan.id);
    expect(l).toMatchObject({
      status: 'closed', percentRepaid: 100, paidCount: 4, overdueCount: 0, nextDue: null, totalOutstanding: 0,
    });
    expect(l.closedAt).toBe(TODAY);
    const counts = (await api().get('/api/v1/loans/counts').set(auth(owner))).body.data.counts;
    expect(counts).toMatchObject({ active: 0, closed: 1 });
  });

  test('99.9% paid never shows 100%', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, weekly(borrower.id));
    await pay(owner, loan.id, 13430);
    const l = await getLoan(owner, loan.id);
    expect(l.percentRepaid).toBe(99);
    expect(l.status).toBe('active');
  });
});

describe('the loan of a deleted borrower', () => {
  test('still opens and lists with the borrower name', async () => {
    const { owner, borrower } = await setup('Ramesh');
    const loan = await create(owner, weekly(borrower.id));
    await pay(owner, loan.id, 13440); // closed, so the borrower can be deleted
    expect((await api().delete(`/api/v1/borrowers/${borrower.id}`).set(auth(owner))).status).toBe(200);
    const l = await getLoan(owner, loan.id);
    expect(l.borrower).toMatchObject({ name: 'Ramesh' });
    const items = (await list(owner, '?status=closed')).body.data.items;
    expect(items[0].borrower.name).toBe('Ramesh');
  });
});

describe('another lender', () => {
  test('404 on their loan and its payments / history; never in my list, counts or search', async () => {
    const a = await setup();
    const b = await setup();
    const theirs = await create(b.owner, weekly(b.borrower.id, { loanNumber: 'SECRET-1' }));
    expect((await api().get(`/api/v1/loans/${theirs.id}`).set(auth(a.owner))).status).toBe(404);
    expect((await api().get(`/api/v1/loans/${theirs.id}/transactions`).set(auth(a.owner))).status).toBe(404);
    const payRes = await api().post(`/api/v1/loans/${theirs.id}/payments`).set(auth(a.owner)).send({ mode: 'cash', amount: 1, date: TODAY });
    expect(payRes.status).toBe(404);
    expect((await list(a.owner, '?search=SECRET')).body.data.items).toHaveLength(0);
    expect((await list(a.owner, `?borrowerId=${b.borrower.id}`)).body.data.items).toHaveLength(0);
    expect((await list(a.owner, `?cursor=${theirs.id}`)).status).toBe(200);
    const counts = (await api().get('/api/v1/loans/counts').set(auth(a.owner))).body.data.counts;
    expect(counts.active).toBe(0);
    expect((await getLoan(b.owner, theirs.id)).paidTotal).toBe(0); // nothing paid by A
  });
});

describe('list, search, counts', () => {
  test('search by loan number (any case), borrower mobile and name', async () => {
    const { owner, borrower } = await setup('Sita Devi');
    await create(owner, weekly(borrower.id, { loanNumber: 'RK-42' }));
    expect((await list(owner, '?search=rk-42')).body.data.items).toHaveLength(1);
    expect((await list(owner, `?search=${borrower.mobile.slice(-4)}`)).body.data.items).toHaveLength(1);
    expect((await list(owner, '?search=sita')).body.data.items).toHaveLength(1);
    expect((await list(owner, '?search=nobody')).body.data.items).toHaveLength(0);
  });

  test('counts match walking every page of each status', async () => {
    const { owner, borrower } = await setup();
    const loans = [];
    for (let i = 0; i < 7; i += 1) loans.push(await create(owner, weekly(borrower.id)));
    await pay(owner, loans[0].id, 13440); // closed
    await pay(owner, loans[1].id, 13440); // closed
    await api().post(`/api/v1/loans/${loans[2].id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan typed' });
    const counts = (await api().get('/api/v1/loans/counts').set(auth(owner))).body.data.counts;
    for (const status of ['active', 'closed', 'cancelled']) {
      const seen = new Set();
      let cursor = null;
      do {
        const res = await list(owner, `?status=${status}&limit=2${cursor ? `&cursor=${cursor}` : ''}`);
        res.body.data.items.forEach((x) => seen.add(x.id));
        cursor = res.body.data.nextCursor;
      } while (cursor);
      expect([status, seen.size]).toEqual([status, counts[status]]);
    }
    expect(counts).toMatchObject({ active: 4, closed: 2, cancelled: 1 });
  });

  test('bad list inputs → 400', async () => {
    const { owner } = await setup();
    for (const q of ['?status=late', '?limit=51', '?limit=0', '?cursor=x', '?borrowerId=x']) {
      expect([q, (await list(owner, q)).status]).toEqual([q, 400]);
    }
  });

  test('asOf: a bad or impossible date → 400; far in the future works', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, weekly(borrower.id));
    for (const q of ['?asOf=2026-02-30', '?asOf=tomorrow']) {
      expect((await api().get(`/api/v1/loans/${loan.id}${q}`).set(auth(owner))).status).toBe(400);
    }
    const far = await api().get(`/api/v1/loans/${loan.id}?asOf=2099-01-01`).set(auth(owner));
    expect(far.status).toBe(200);
    expect(far.body.data.loan.overdueCount).toBe(4);
  });

  test('a loan saved by hand with missing optional fields still opens (no crash)', async () => {
    const { owner, borrower } = await setup();
    const loan = await create(owner, weekly(borrower.id));
    await Loan.updateOne({ _id: loan.id }, { $unset: { note: 1, charges: 1, penaltyGraceDays: 1 } });
    const res = await api().get(`/api/v1/loans/${loan.id}`).set(auth(owner));
    expect(res.status).toBe(200);
  });
});
