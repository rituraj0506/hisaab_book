/**
 * Employee panel, Feature 7: late borrowers by days late, a whole section to one employee.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const must = async (who, method, url, body) => {
  const req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  const res = await (body ? req.send(body) : req);
  if (res.status >= 300) throw new Error(`${url}: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data;
};
const sections = (o) => must(o, 'get', '/employees/late-borrowers');
const assign = (o, ids, e) => must(o, 'post', '/employees/assign', { borrowerIds: ids, employeeId: e.id });

/** One EMI of 1 100, due `days` ago. */
const lateLoan = async (owner, borrower, days) => (await must(owner, 'post', '/loans', {
  kind: 'emi', borrowerId: borrower.id, principal: 1000, givenOn: addDays(TODAY, -days - 7),
  interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 1, frequency: 'weekly' },
})).loan;

test('sections: edges 30/31/60/61/90/91/180/181; due today is not late; the same days as the risk report', async () => {
  const owner = await registerOwner();
  const want = { 0: null, 1: '1-30', 30: '1-30', 31: '31-60', 60: '31-60', 61: '61-90', 90: '61-90', 91: '91-180', 180: '91-180', 181: '180+' };
  for (const days of Object.keys(want)) await lateLoan(owner, await createBorrower(owner, { name: `Late ${days}` }), Number(days));
  const data = await sections(owner);
  expect(data.buckets.map((b) => b.key)).toEqual(['1-30', '31-60', '61-90', '91-180', '180+']);
  expect(Object.fromEntries(data.items.map((i) => [i.days, i.bucket]))).toEqual(
    Object.fromEntries(Object.entries(want).filter(([, key]) => key)),
  );
  expect(data.items[0]).toMatchObject({ name: 'Late 181', days: 181, lateAmount: 1100, lateLoans: 1, collector: null });
  const { par } = await must(owner, 'get', '/reports/par');
  expect(data.items.map((i) => i.days)).toEqual(par.items.map((i) => i.days));
});

test('31–60 to one employee, 61–90 to another; two loans in two sections: only in the later one', async () => {
  const owner = await registerOwner();
  const [suresh, bina] = [await createEmployee(owner, { name: 'Suresh' }), await createEmployee(owner, { name: 'Bina' })];
  const [x, y, both] = [await createBorrower(owner), await createBorrower(owner), await createBorrower(owner)];
  await lateLoan(owner, x, 45);
  await lateLoan(owner, y, 70);
  await lateLoan(owner, both, 40);
  await lateLoan(owner, both, 80);
  const { items } = await sections(owner);
  const ids = (key) => items.filter((i) => i.bucket === key).map((i) => i.id);
  expect([ids('31-60'), ids('61-90')]).toEqual([[x.id], [both.id, y.id]]);
  expect(items[0]).toMatchObject({ id: both.id, days: 80, lateAmount: 2200, lateLoans: 2 });

  await assign(owner, ids('31-60'), suresh);
  await assign(owner, ids('61-90'), bina);
  const theirs = async (e) => (await must(e, 'get', '/staff/borrowers?view=overdue')).items.map((b) => [b.id, b.late.days]);
  expect(await theirs(suresh)).toEqual([[x.id, 45]]);
  expect(await theirs(bina)).toEqual([[both.id, 80], [y.id, 70]]);
  expect((await sections(owner)).items.map((i) => i.collector.name)).toEqual(['Bina', 'Bina', 'Suresh']);

  // Paid: no longer late, but still with the employee until the lender changes it.
  const loan = (await must(owner, 'get', `/borrowers/${x.id}/loans`)).items?.[0];
  await must(owner, 'post', `/loans/${loan.id}/payments`, { amount: 1100, mode: 'cash' });
  expect((await sections(owner)).items.map((i) => i.id)).toEqual([both.id, y.id]);
  expect((await must(suresh, 'get', '/staff/borrowers')).items.map((b) => b.id)).toEqual([x.id]);
});

test('no interest, principal or balance; only the own borrowers', async () => {
  const owner = await registerOwner();
  await lateLoan(owner, await createBorrower(owner), 45);
  expect(JSON.stringify(await sections(owner))).not.toMatch(/interest|principal|outstanding|balance/i);
  expect((await sections(await registerOwner())).items).toEqual([]);
});
