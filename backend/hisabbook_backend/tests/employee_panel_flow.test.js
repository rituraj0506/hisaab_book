/**
 * Employee panel, all 8 features together, as on a real day: and the lender's numbers are the
 * same as when the lender does everything alone.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createEmployee, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const ALL_ON = { overview: true, collectPayment: true, overdue: true, addBorrower: true };
const call = (who, method, url, body) => {
  const req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  return body ? req.send(body) : req;
};
const must = async (...a) => {
  const res = await call(...a);
  if (res.status >= 300) throw new Error(`${a[1]} ${a[2]}: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data;
};
/** 5 weekly EMIs of 2 200, given 45 days ago: all late, the oldest 38 days. */
const giveLoan = async (owner, borrowerId) => (await must(owner, 'post', '/loans', {
  kind: 'emi', borrowerId, principal: 10000, givenOn: addDays(TODAY, -45),
  interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 5, frequency: 'weekly' },
  penalty: { amount: 50, graceDays: 0 },
})).loan;

const MONEY = ['principalOutstanding', 'totalOutstanding', 'overdueAmount', 'daysOverdue', 'penaltyLeft', 'nextDue', 'status'];
const money = async (owner, id) => {
  const { loan } = await must(owner, 'get', `/loans/${id}`);
  return Object.fromEntries(MONEY.map((k) => [k, loan[k]]));
};

test('the whole day: add, assign by days late, collect, approve, report, take back, turn off', async () => {
  const owner = await registerOwner();
  const suresh = await createEmployee(owner, { name: 'Suresh', permissions: ALL_ON });
  const bina = await createEmployee(owner, { name: 'Bina', permissions: ALL_ON });

  // 8: Suresh adds a borrower; only the lender gives the loan.
  const { borrower } = await must(suresh, 'post', '/staff/borrowers', { name: 'New Person', mobile: '9123400001' });
  const loan = await giveLoan(owner, borrower.id);

  // 7 + 2: late 31-60, the lender moves the section to Bina; Suresh loses them at once.
  const { items } = await must(owner, 'get', '/employees/late-borrowers');
  expect(items).toMatchObject([{ id: borrower.id, bucket: '31-60', collector: { name: 'Suresh' } }]);
  await must(owner, 'post', '/employees/assign', { borrowerIds: [borrower.id], employeeId: bina.id });
  expect((await must(suresh, 'get', '/staff/borrowers')).items).toEqual([]);
  expect((await call(suresh, 'post', `/staff/loans/${loan.id}/collections`, { amount: 100, mode: 'cash' })).status).toBe(404);

  // 3: Bina sees what is late, not the loan's inside.
  const seen = await must(bina, 'get', `/staff/borrowers/${borrower.id}`);
  expect(seen.borrower.late).toMatchObject({ amount: 11000, count: 5, days: 38 });
  expect(JSON.stringify(seen)).not.toMatch(/interest|principal|outstanding|addedBy/i);

  // 4: collecting changes nothing on the loan. 5: approving does, once.
  const before = await money(owner, loan.id);
  const { collection } = await must(bina, 'post', `/staff/loans/${loan.id}/collections`, { amount: 2200, mode: 'cash' });
  expect(await money(owner, loan.id)).toEqual(before);
  await Promise.all([1, 2].map(() => call(owner, 'post', `/collection-requests/${collection.id}/approve`)));
  const after = await money(owner, loan.id);
  expect(before.totalOutstanding - after.totalOutstanding).toBe(2200);

  // Rejected money leaves the loan alone.
  const wrong = (await must(bina, 'post', `/staff/loans/${loan.id}/collections`, { amount: 500, mode: 'upi' })).collection;
  await must(owner, 'post', `/collection-requests/${wrong.id}/reject`, { reason: 'Not received' });
  expect(await money(owner, loan.id)).toEqual(after);

  // 6: under Bina's name, equal to the collection report.
  const dates = `from=${TODAY}&to=${TODAY}`;
  const { report } = await must(owner, 'get', `/reports/employees?${dates}`);
  expect(report.people.find((p) => p.id === bina.id)).toMatchObject({ received: { count: 1, amount: 2200 }, rejected: { count: 1, amount: 500 } });
  const { statement } = await must(owner, 'get', `/reports/statement?type=collection&${dates}`);
  expect(report.totals.received.amount).toBe(statement.totals.amount);

  // 1: login off = out at once; the old collection keeps the name.
  await must(owner, 'post', `/employees/${bina.id}/disable`);
  expect((await call(bina, 'get', '/staff/home')).status).toBe(401);
  const still = (await must(owner, 'get', `/reports/employees?${dates}`)).report;
  expect(still.people.find((p) => p.id === bina.id)).toMatchObject({ name: 'Bina', active: false, received: { amount: 2200 } });
});

test('money through an employee leaves the loan and the reports exactly as money taken by the lender', async () => {
  const pay = [{ amount: 1500.5, mode: 'cash' }, { amount: 2899.5, mode: 'upi' }, { amount: 100, mode: 'cash', purpose: 'penalty' }];
  const results = [];
  for (const throughEmployee of [false, true]) {
    const owner = await registerOwner();
    const b = await createBorrower(owner);
    const loan = await giveLoan(owner, b.id);
    const e = await createEmployee(owner, { permissions: ALL_ON });
    await must(owner, 'post', '/employees/assign', { borrowerIds: [b.id], employeeId: e.id });
    for (const p of pay) {
      if (!throughEmployee) await must(owner, 'post', `/loans/${loan.id}/payments`, p);
      else {
        const { collection } = await must(e, 'post', `/staff/loans/${loan.id}/collections`, p);
        await must(owner, 'post', `/collection-requests/${collection.id}/approve`);
      }
    }
    const { kamai } = await must(owner, 'get', '/reports/kamai');
    const { dashboard: dash } = await must(owner, 'get', '/dashboard');
    const { par } = await must(owner, 'get', '/reports/par');
    const { loan: whole } = await must(owner, 'get', `/loans/${loan.id}`);
    results.push({
      money: await money(owner, loan.id),
      schedule: whole.installments,
      book: dash.loanBook,
      today: dash.collectedToday,
      kamai: kamai.total,
      par: par.buckets,
    });
  }
  expect(Object.values(results[0].money)).not.toContain(undefined);
  expect(Object.values(results[0])).not.toContain(undefined);
  expect(results[1]).toEqual(results[0]);
});
