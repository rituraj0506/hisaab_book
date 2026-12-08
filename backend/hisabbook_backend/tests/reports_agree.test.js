/**
 * Module 12 (reports) — every report agrees with the screens and with itself, on one busy
 * book: loans given this month (charges cut, upfront interest, a separate charge), late
 * kishte with penalty, part payments, a penalty payment, a waive, a settle, a cancel, an undo.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
afterEach(clearDb);

const TODAY = todayInIndia();
const MONTH_START = `${TODAY.slice(0, 8)}01`;
const auth = (o) => ({ Authorization: o.auth });
const paise = (r) => Math.round(r * 100);
const sumP = (rows, f) => rows.reduce((t, r) => t + paise(r[f]), 0);

async function create(o, body) {
  const res = await api().post('/api/v1/loans').set(auth(o)).send(body);
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
}
async function pay(o, id, body) {
  const res = await api().post(`/api/v1/loans/${id}/payments`).set(auth(o)).send({ mode: 'cash', date: TODAY, ...body });
  if (res.status !== 201) throw new Error(`pay ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.payment;
}
const get = async (o, path) => {
  const res = await api().get(`/api/v1${path}`).set(auth(o));
  if (res.status !== 200) throw new Error(`${path} ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data;
};
const report = async (o, type, q = '') => (await get(o, `/reports/statement?type=${type}${q}`)).statement;

const daily = (borrowerId, daysAgo, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 10000,
  givenOn: addDays(TODAY, -daysAgo),
  interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' },
  emi: { count: 10, frequency: 'daily' },
  penalty: { amount: 30, graceDays: 0 },
  ...extra,
});

let owner;
let ctx;

beforeEach(async () => {
  owner = await registerOwner();
  const ram = await createBorrower(owner, { name: 'Ram' });
  const sita = await createBorrower(owner, { name: 'Sita' });
  const old = await create(owner, daily(ram.id, 40)); // fully late, last month or earlier
  const late = await create(owner, daily(sita.id, 5, { charges: [{ name: 'File', amount: 200 }] })); // cut
  const fresh = await create(owner, daily(sita.id, 0, { upfrontInterest: true })); // given today
  const sep = await create(owner, daily(ram.id, 0, { charges: [{ name: 'Visit', amount: 150 }], chargesCollection: 'separate' }));
  const settled = await create(owner, daily(ram.id, 3));
  const cancelled = await create(owner, daily(sita.id, 0));
  await api().post(`/api/v1/loans/${cancelled.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan' });
  await pay(owner, late.id, { amount: 1500 });
  await pay(owner, late.id, { amount: 30, purpose: 'penalty' });
  await pay(owner, sep.id, { amount: 150, mode: 'upi' });
  await pay(owner, old.id, { amount: 777, mode: 'bank' });
  const undone = await pay(owner, old.id, { amount: 5 });
  await api().post(`/api/v1/loans/${old.id}/payments/${undone.id}/undo`).set(auth(owner)).send({ reason: 'Typed wrong' });
  await api().post(`/api/v1/loans/${old.id}/penalties`).set(auth(owner)).send({ action: 'waive', amount: 30, kishtNo: 1, reason: 'Good customer' });
  await api().post(`/api/v1/loans/${settled.id}/settle`).set(auth(owner)).send({ mode: 'cash', date: TODAY, discount: 100 });
  ctx = { old, late, fresh, sep, settled, cancelled };
}, 180000);

const range = `&from=${MONTH_START}&to=${TODAY}`;

test('collection report = Home "collected this month" = Graphs; its parts and modes add up', async () => {
  const r = await report(owner, 'collection', range);
  const d = (await get(owner, '/dashboard')).dashboard;
  const m = (await get(owner, `/reports/monthly?month=${TODAY.slice(0, 7)}`)).monthly;
  expect(paise(r.totals.amount)).toBe(paise(d.collectedThisMonth.amount));
  expect(paise(r.totals.amount)).toBe(paise(m.collected.total));
  expect(r.totals.count).toBe(d.collectedThisMonth.count);
  expect(paise(r.totals.amount)).toBe(
    paise(r.totals.principal) + paise(r.totals.interest) + paise(r.totals.penalty) + paise(r.totals.charges),
  );
  expect(Object.values(r.totals.byMode).reduce((t, v) => t + paise(v), 0)).toBe(paise(r.totals.amount));
  expect(sumP(r.rows, 'amount')).toBe(paise(r.totals.amount));
  expect(r.rows.some((x) => x.amount === 5)).toBe(false); // undone left out
}, 180000);

test('lent report = Home "given this month" (money handed over); cancelled left out', async () => {
  const r = await report(owner, 'lent', range);
  const d = (await get(owner, '/dashboard')).dashboard;
  expect(paise(r.totals.payout)).toBe(paise(d.givenThisMonth.amount));
  expect(r.rows.some((x) => x.loanNumber === ctx.cancelled.loanNumber)).toBe(false);
  for (const x of r.rows) {
    expect(paise(x.principal) - paise(x.charges) - paise(x.upfrontInterest)).toBe(paise(x.payout));
  }
}, 180000);

test('overdue report = Collections late list and Home late amount', async () => {
  const r = await report(owner, 'overdue');
  const c = (await get(owner, '/collections?view=overdue&limit=100'));
  const d = (await get(owner, '/dashboard')).dashboard;
  expect(r.totals.count).toBe(c.summary.overdue.count);
  expect(paise(r.totals.overdue)).toBe(paise(c.summary.overdue.amount));
  expect(paise(r.totals.overdue)).toBe(paise(d.overdue.amount));
  expect(sumP(r.rows, 'overdue')).toBe(paise(r.totals.overdue));
}, 180000);

test('PAR: loan book = Home loan book; buckets cover every open loan; PAR 1+ ≥ 30+ ≥ 90+', async () => {
  const p = (await get(owner, '/reports/par')).par;
  const d = (await get(owner, '/dashboard')).dashboard;
  expect(paise(p.loanBook.amount)).toBe(paise(d.loanBook.total));
  expect(p.loanBook.count).toBe(d.activeLoans);
  expect(p.buckets.reduce((t, b) => t + b.count, 0)).toBe(d.activeLoans);
  expect(p.buckets.reduce((t, b) => t + paise(b.balance), 0)).toBe(paise(p.loanBook.amount));
  const [p1, p30, p90] = p.par;
  expect(p1.amount).toBeGreaterThanOrEqual(p30.amount);
  expect(p30.amount).toBeGreaterThanOrEqual(p90.amount);
  for (const x of p.par) expect(x.percent).toBeLessThanOrEqual(100);
}, 180000);

test('interest and penalty reports = each loan\'s own numbers; rows balance', async () => {
  for (const scope of ['open', 'all']) {
    for (const type of ['interest', 'penalty']) {
      const r = await report(owner, type, `&scope=${scope}`);
      for (const x of r.rows) {
        expect([type, x.loanNumber, paise(x.total)]).toEqual([type, x.loanNumber, paise(x.paid) + paise(x.waived) + paise(x.left)]);
      }
      expect(sumP(r.rows, 'left')).toBe(paise(r.totals.left));
      expect(r.rows.some((x) => x.loanNumber === ctx.cancelled.loanNumber)).toBe(false);
    }
  }
  const interest = await report(owner, 'interest', '&scope=all');
  for (const l of [ctx.old, ctx.late, ctx.fresh, ctx.settled]) {
    const loan = (await get(owner, `/loans/${l.id}`)).loan;
    const row = interest.rows.find((x) => x.loanNumber === l.loanNumber);
    expect([l.loanNumber, row.total, row.paid, row.waived, row.left]).toEqual([
      l.loanNumber, loan.interestSummary.total, loan.interestSummary.paid, loan.interestSummary.waived, loan.interestSummary.left,
    ]);
  }
}, 180000);

test('expected repayments: due − paid = left on every row and in the totals', async () => {
  const r = await report(owner, 'expected', `&from=${addDays(TODAY, -45)}&to=${addDays(TODAY, 10)}`);
  for (const x of r.rows) expect(paise(x.due) - paise(x.paid)).toBe(paise(x.left));
  expect(paise(r.totals.due) - paise(r.totals.paid)).toBe(paise(r.totals.left));
}, 180000);

test('Profit: the year view\'s bar for this year = the sum of this year\'s month bars', async () => {
  const months = (await get(owner, '/reports/kamai?period=month')).kamai;
  const years = (await get(owner, '/reports/kamai?period=year')).kamai;
  const thisYear = years.bars.find((b) => b.key === TODAY.slice(0, 4));
  expect(paise(thisYear.total)).toBe(months.bars.reduce((t, b) => t + paise(b.total), 0));
  expect(paise(months.total.total)).toBe(months.bars.reduce((t, b) => t + paise(b.total), 0));
}, 180000);
