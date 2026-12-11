/**
 * Collections by date (client requirement #2, Step A): GET /collections/dues.
 * Dates are relative to today (India) so the tests never go stale.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (o) => ({ Authorization: o.auth });
const create = async (o, body) => {
  const res = await api().post('/api/v1/loans').set(auth(o)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};
const pay = (o, id, body) => api().post(`/api/v1/loans/${id}/payments`).set(auth(o)).send({ mode: 'cash', date: TODAY, ...body });
const dues = async (o, q = '') => {
  const res = await api().get(`/api/v1/collections/dues${q}`).set(auth(o));
  if (res.status !== 200) throw new Error(`dues ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data;
};
/** ₹10,000 at 10% on the loan, 10 daily kishte of ₹1,100, given `daysAgo` days ago. */
const daily = (borrowerId, daysAgo, extra = {}) => ({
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

describe('GET /collections/dues — inputs', () => {
  test('needs login; bad mode / dates / range → 400', async () => {
    expect((await api().get('/api/v1/collections/dues')).status).toBe(401);
    const { owner } = await setup();
    for (const q of [
      '?mode=late',
      '?from=2026-02-30',
      '?to=tomorrow',
      `?from=${TODAY}&to=${addDays(TODAY, -1)}`,
      `?from=${addDays(TODAY, -400)}&to=${TODAY}`,
      '?limit=0',
    ]) {
      const res = await api().get(`/api/v1/collections/dues${q}`).set(auth(owner));
      expect([q, res.status]).toEqual([q, 400]);
    }
  });

  test('nothing open → empty, zero total', async () => {
    const { owner } = await setup();
    expect(await dues(owner)).toMatchObject({ mode: 'collect', from: TODAY, to: TODAY, total: { loans: 0, kishte: 0, amount: 0 }, items: [], nextCursor: null });
  });
});

describe('collect: any date, month or range', () => {
  test('default today = only today\'s kisht, same as Home "due today"', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, daily(sandeep.id, 3)); // kishte 1, 2 late; 3 today; 4… coming
    const d = await dues(owner);
    expect(d.total).toEqual({ loans: 1, kishte: 1, amount: 1100 });
    expect(d.items[0]).toMatchObject({ firstDueOn: TODAY, daysLate: 0, amount: 1100, kishte: [{ no: 3, dueOn: TODAY, left: 1100, late: false }] });
    expect(d.items[0].loan.borrower.name).toBe('Sandeep');
    const home = (await api().get('/api/v1/dashboard').set(auth(owner))).body.data.dashboard;
    expect(d.total.amount).toBe(home.dueToday.amount);
  });

  test('a past range, a future date, and a range over both', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, daily(sandeep.id, 3));
    const past = await dues(owner, `?from=${addDays(TODAY, -2)}&to=${addDays(TODAY, -1)}`);
    expect(past.items[0].kishte.map((k) => [k.no, k.late])).toEqual([[1, true], [2, true]]);
    expect(past.items[0].daysLate).toBe(2);
    const tomorrow = await dues(owner, `?from=${addDays(TODAY, 1)}`);
    expect(tomorrow).toMatchObject({ from: addDays(TODAY, 1), to: addDays(TODAY, 1), total: { kishte: 1, amount: 1100 } });
    expect(tomorrow.items[0].kishte[0].no).toBe(4);
    const all = await dues(owner, `?from=${addDays(TODAY, -10)}&to=${addDays(TODAY, 30)}`);
    expect(all.total).toEqual({ loans: 1, kishte: 10, amount: 11000 });
  });

  test('part payment lowers what is left; paid kishte drop out; a closed loan is gone', async () => {
    const { owner, sandeep, amit } = await setup();
    const a = await create(owner, daily(sandeep.id, 3));
    const b = await create(owner, daily(amit.id, 3));
    await pay(owner, a.id, { amount: 1500 }); // kisht 1 paid, 400 of kisht 2
    const range = `?from=${addDays(TODAY, -2)}&to=${TODAY}`;
    const d = await dues(owner, range);
    const rowA = d.items.find((i) => i.loan.id === a.id);
    expect(rowA.kishte.map((k) => [k.no, k.left])).toEqual([[2, 700], [3, 1100]]);
    expect(rowA.amount).toBe(1800);
    await api().post(`/api/v1/loans/${b.id}/settle`).set(auth(owner)).send({ mode: 'cash' });
    const after = await dues(owner, range);
    expect(after.items.map((i) => i.loan.id)).toEqual([a.id]);
  });

  test('penalty is never part of the amount (kisht only)', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, daily(sandeep.id, 3, { penalty: { amount: 99, graceDays: 0 } }));
    const d = await dues(owner, `?from=${addDays(TODAY, -2)}&to=${TODAY}`);
    expect(d.total.amount).toBe(3300);
  });
});

describe('overdue: due on the chosen dates and still unpaid', () => {
  test('default = every late kisht; same as Home "late"; most days late first', async () => {
    const { owner, sandeep, amit } = await setup();
    await create(owner, daily(sandeep.id, 3)); // 2 late
    await create(owner, daily(amit.id, 6)); // 5 late
    const d = await dues(owner, '?mode=overdue');
    expect(d).toMatchObject({ mode: 'overdue', from: null, to: addDays(TODAY, -1) });
    expect(d.items.map((i) => [i.loan.borrower.name, i.daysLate, i.kishte.length])).toEqual([['Amit', 5, 5], ['Sandeep', 2, 2]]);
    expect(d.total).toEqual({ loans: 2, kishte: 7, amount: 7700 });
    const home = (await api().get('/api/v1/dashboard').set(auth(owner))).body.data.dashboard;
    expect(d.total.amount).toBe(home.overdue.amount);
  });

  test('one past date; a range reaching the future stops at yesterday; today alone is empty', async () => {
    const { owner, sandeep } = await setup();
    await create(owner, daily(sandeep.id, 3));
    const y = await dues(owner, `?mode=overdue&from=${addDays(TODAY, -1)}&to=${addDays(TODAY, -1)}`);
    expect(y.items[0].kishte.map((k) => k.no)).toEqual([2]);
    const wide = await dues(owner, `?mode=overdue&from=${addDays(TODAY, -5)}&to=${addDays(TODAY, 5)}`);
    expect(wide.to).toBe(addDays(TODAY, -1));
    expect(wide.total.kishte).toBe(2);
    const today = await dues(owner, `?mode=overdue&from=${TODAY}&to=${TODAY}`);
    expect(today.total).toEqual({ loans: 0, kishte: 0, amount: 0 });
  });
});

describe('search, paging, other lenders', () => {
  test('search by name, loan number and vehicle number; total follows the search', async () => {
    const { owner, sandeep, amit } = await setup();
    await create(owner, daily(sandeep.id, 3, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP32AB1234' } }));
    const b = await create(owner, daily(amit.id, 3));
    const range = `&from=${addDays(TODAY, -2)}&to=${TODAY}`;
    expect((await dues(owner, `?search=sand${range}`)).items.map((i) => i.loan.borrower.name)).toEqual(['Sandeep']);
    expect((await dues(owner, `?search=${b.loanNumber}${range}`)).items.map((i) => i.loan.id)).toEqual([b.id]);
    const byVehicle = await dues(owner, `?search=${encodeURIComponent('up 32-ab')}${range}`);
    expect(byVehicle.items.map((i) => i.loan.borrower.name)).toEqual(['Sandeep']);
    expect(byVehicle.items[0].loan.asset.vehicleNumber).toBe('UP32AB1234');
    expect(byVehicle.total.amount).toBe(3300);
  });

  test('pages of 1: every loan once, in order; total the same on every page; bad cursor → 400', async () => {
    const { owner } = await setup();
    for (const [name, ago] of [['Chetan', 3], ['Bina', 5], ['Arun', 4]]) {
      const b = await createBorrower(owner, { name });
      await create(owner, daily(b.id, ago));
    }
    const seen = [];
    let cursor = null;
    do {
      const page = await dues(owner, `?mode=overdue&limit=1${cursor ? `&cursor=${cursor}` : ''}`);
      expect(page.total.loans).toBe(3);
      seen.push(page.items[0].loan.borrower.name);
      cursor = page.nextCursor;
    } while (cursor);
    expect(seen).toEqual(['Bina', 'Arun', 'Chetan']); // 4, 3, 2 days late
    expect((await api().get('/api/v1/collections/dues?cursor=garbage').set(auth(owner))).status).toBe(400);
  });

  test("another lender's loans are never listed or counted", async () => {
    const a = await setup();
    const b = await setup();
    await create(b.owner, daily(b.sandeep.id, 3));
    const d = await dues(a.owner, `?from=${addDays(TODAY, -5)}&to=${TODAY}`);
    expect(d.total).toEqual({ loans: 0, kishte: 0, amount: 0 });
  });
});
