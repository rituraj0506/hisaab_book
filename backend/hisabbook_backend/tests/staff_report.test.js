/**
 * Employee panel, Feature 9: reports an employee downloads. The lender's own numbers, of the
 * assigned borrowers only; no balance, dealer, interest or principal, and nothing after this month.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const [Y, M] = TODAY.split('-').map(Number);
const MONTH_END = new Date(Date.UTC(Y, M, 0)).toISOString().slice(0, 10);
const FROM = addDays(TODAY, -60);
const as = (who, method, url, body) => {
  const req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  return body ? req.send(body) : req;
};
const report = async (who, query) => {
  const res = await as(who, 'get', `${who.user?.role === 'owner' ? '/reports/statement' : '/staff/reports'}?${query}`);
  if (res.status !== 200) throw new Error(`${query}: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.statement;
};
const assign = (owner, ids, employeeId) => as(owner, 'post', '/employees/assign', { borrowerIds: ids, employeeId });

/** 10 000 + 10% in 12 weekly EMIs, given 21 days ago: late, and still running after this month. */
async function giveLoan(owner, borrower) {
  const res = await as(owner, 'post', '/loans', {
    kind: 'emi', borrowerId: borrower.id, principal: 10000, givenOn: addDays(TODAY, -21),
    interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 12, frequency: 'weekly' },
    penalty: { amount: 50, graceDays: 0 }, assignedTo: 'Sharma Motors',
  });
  if (res.status !== 201) throw new Error(JSON.stringify(res.body));
  return res.body.data.loan;
}

async function setup() {
  const owner = await registerOwner();
  const e = await createEmployee(owner, { permissions: { downloadReports: true } });
  const mine = await createBorrower(owner, { name: 'Mine Person', address: { line: 'House 1', city: 'Rampur' } });
  const other = await createBorrower(owner, { name: 'Other Person' });
  await giveLoan(owner, mine);
  await giveLoan(owner, other);
  await assign(owner, [mine.id], e.id);
  return { owner, e, mine, other };
}

const QUERIES = [
  `type=expected&from=${FROM}&to=${MONTH_END}`,
  `type=expected&from=${FROM}&to=${MONTH_END}&show=unpaid`,
  'type=overdue',
  `type=overdue&from=${FROM}&to=${TODAY}`,
  'type=penalty',
  'type=penalty&scope=all',
  `type=penalty&from=${FROM}&to=${TODAY}`,
];

test.each(QUERIES)('the same rows as the lender, own borrowers only: %s', async (q) => {
  const { owner, e } = await setup();
  const [own, all] = [await report(e, q), await report(owner, q)];
  const theirs = all.rows.filter((r) => r.borrower === 'Mine Person');
  expect(theirs.length).toBeGreaterThan(0);
  expect(all.rows.length).toBeGreaterThan(theirs.length); // the other one is in the lender's
  expect(own.rows).toHaveLength(theirs.length);
  own.rows.forEach((r, i) => expect(theirs[i]).toMatchObject(r));
  // Totals are of these rows, not of the lender's.
  const field = { expected: 'left', overdue: 'overdue', penalty: 'left' }[own.type];
  expect(own.totals[field]).toBeCloseTo(own.rows.reduce((t, r) => t + r[field], 0), 2);
  if (own.type === 'penalty') expect(own.customers.map((c) => c.borrower)).toEqual(['Mine Person']);
  expect(JSON.stringify(own)).not.toMatch(/balance|interest|principal|assignedTo|Sharma|loanId|Other Person|aadhaar|"pan"|notes/i);
});

test('dates stop at the end of this month, so the total left cannot be added up', async () => {
  const { owner, e } = await setup();
  const q = `type=expected&from=${FROM}&to=${addDays(TODAY, 200)}`;
  const own = await report(e, q);
  expect(own.to).toBe(MONTH_END);
  expect(own.rows.every((r) => r.dueOn <= MONTH_END)).toBe(true);
  const full = (await report(owner, q)).rows.filter((r) => r.borrower === 'Mine Person');
  expect(own.rows.length).toBeLessThan(full.length);
  const next = addDays(MONTH_END, 1);
  const res = await as(e, 'get', `/staff/reports?type=expected&from=${next}&to=${addDays(next, 10)}`);
  expect([res.status, res.body.message]).toEqual([400, 'Choose dates up to the end of this month.']);
});

test('off for a new employee; the lender switches it on and off', async () => {
  const { owner } = await setup();
  const e = await createEmployee(owner, { name: 'New One', mobile: '9123499999' });
  const ask = () => as(e, 'get', '/staff/reports?type=overdue');
  expect((await ask()).body.code).toBe('FEATURE_OFF');
  await as(owner, 'patch', `/employees/${e.id}`, { permissions: { downloadReports: true } });
  expect((await ask()).body.data.statement.rows).toEqual([]); // nobody assigned yet
  await as(owner, 'patch', `/employees/${e.id}`, { permissions: { downloadReports: false } });
  expect((await ask()).status).toBe(403);
});

test('a borrower moved to somebody else is gone from the reports at once', async () => {
  const { owner, e, mine, other } = await setup();
  await assign(owner, [mine.id], null);
  await assign(owner, [other.id], e.id);
  expect((await report(e, 'type=overdue')).rows.map((r) => r.borrower)).toEqual(['Other Person']);
});

test('only these three reports, and the lender is refused', async () => {
  const { owner, e } = await setup();
  for (const type of ['collection', 'interest', 'lent', 'par', 'kamai', 'employees', '']) {
    expect((await as(e, 'get', `/staff/reports?type=${type}&from=${FROM}&to=${TODAY}`)).status).toBe(400);
  }
  expect((await as(e, 'get', '/staff/reports?type=expected')).status).toBe(400); // needs dates
  expect((await as(e, 'get', '/reports/statement?type=overdue')).body.code).toBe('OWNER_ONLY');
  expect((await as(owner, 'get', '/staff/reports?type=overdue')).status).toBe(403);
});

test('late borrowers assigned from Risk by section: in that employee\'s reports, as on the Risk page', async () => {
  const owner = await registerOwner();
  const on = { permissions: { downloadReports: true } };
  const a = await createEmployee(owner, { ...on, name: 'Suresh', mobile: '9123400011' });
  const b = await createEmployee(owner, { ...on, name: 'Bina', mobile: '9123400012' });
  // First EMI 7 days after the loan: late by these many days today.
  const lateBy = async (name, days) => {
    const borrower = await createBorrower(owner, { name });
    const res = await as(owner, 'post', '/loans', {
      kind: 'emi', borrowerId: borrower.id, principal: 10000, givenOn: addDays(TODAY, -days - 7),
      interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 12, frequency: 'weekly' },
      penalty: { amount: 50, graceDays: 0 },
    });
    expect(res.status).toBe(201);
  };
  for (const [name, days] of [['D30', 30], ['D31', 31], ['D60', 60], ['D61', 61], ['D90', 90]]) await lateBy(name, days);

  const late = (await as(owner, 'get', '/employees/late-borrowers')).body.data.items;
  const section = (from, to) => late.filter((x) => x.days >= from && x.days <= to).map((x) => x.id);
  await assign(owner, section(31, 60), a.id);
  await assign(owner, section(61, 90), b.id);

  const sameAsRisk = async (e, bucket) => {
    const risk = (await as(owner, 'get', `/reports/par?bucket=${bucket}`)).body.data.par.items;
    const { rows } = await report(e, 'type=overdue');
    expect(rows.map((r) => [r.borrower, r.days, r.overdue]))
      .toEqual(risk.map((r) => [r.loan.borrower.name, r.days, r.overdueAmount]));
    return rows.map((r) => r.borrower);
  };
  expect(await sameAsRisk(a, '31-60')).toEqual(['D60', 'D31']);
  expect(await sameAsRisk(b, '61-90')).toEqual(['D90', 'D61']);
  for (const q of ['type=penalty', `type=expected&from=${addDays(TODAY, -100)}&to=${TODAY}`]) {
    expect([...new Set((await report(a, q)).rows.map((r) => r.borrower))].sort()).toEqual(['D31', 'D60']);
  }

  // Moved to the other employee: out of one report, in the other, at once.
  await assign(owner, section(60, 60), b.id);
  expect((await report(a, 'type=overdue')).rows.map((r) => r.borrower)).toEqual(['D31']);
  expect((await report(b, 'type=overdue')).rows.map((r) => r.borrower)).toEqual(['D90', 'D61', 'D60']);
});
