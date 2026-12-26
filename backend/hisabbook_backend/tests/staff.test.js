/**
 * Employee panel, Feature 3: what an employee sees. Only assigned borrowers, the same amounts as
 * the lender's screens, and never interest, principal, the total left, Aadhaar, PAN or notes.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower, createEmployee, validAadhaar } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const as = (who, method, url, body) => {
  const req = api()[method](`/api/v1${url}`).set('Authorization', who.auth);
  return body ? req.send(body) : req;
};
const data = async (who, url) => {
  const res = await as(who, 'get', url);
  if (res.status !== 200) throw new Error(`${url}: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data;
};
const assign = (owner, ids, employeeId) => as(owner, 'post', '/employees/assign', { borrowerIds: ids, employeeId });

/** Weekly EMI loan of 10 000 + 10% in 5 EMIs of 2 200, given `daysAgo`: first EMI after 7 days. */
async function giveLoan(owner, borrower, daysAgo, extra = {}) {
  const res = await as(owner, 'post', '/loans', {
    kind: 'emi', borrowerId: borrower.id, principal: 10000, givenOn: addDays(TODAY, -daysAgo),
    interest: { mode: 'rate', ratePercent: 10, ratePer: 'loan' }, emi: { count: 5, frequency: 'weekly' },
    penalty: { amount: 50, graceDays: 0 }, ...extra,
  });
  if (res.status !== 201) throw new Error(JSON.stringify(res.body));
  return res.body.data.loan;
}

/** A lender with an employee and three borrowers: late + due today, not due yet, somebody else's. */
async function setup() {
  const owner = await registerOwner();
  const e = await createEmployee(owner);
  const late = await createBorrower(owner, {
    name: 'Late Person', aadhaar: validAadhaar(), pan: 'ABCPE1234F', notes: 'Private note',
    address: { line: 'House 12', city: 'Rampur' },
  });
  const fine = await createBorrower(owner, { name: 'Fine Person' });
  const other = await createBorrower(owner, { name: 'Other Person' });
  const lateLoan = await giveLoan(owner, late, 21, { note: 'Secret loan note' }); // due -14, -7, today
  await giveLoan(owner, fine, 3);
  await giveLoan(owner, other, 21);
  await assign(owner, [late.id, fine.id], e.id);
  return { owner, e, late, fine, other, lateLoan };
}

test('home and lists: only assigned borrowers; late, due today and next', async () => {
  const { e, late, fine } = await setup();
  const { home } = await data(e, '/staff/home');
  expect(home).toMatchObject({
    asOf: TODAY, borrowers: 2,
    waiting: { count: 0, amount: 0 },
    overview: { dueToday: { count: 1, amount: 2200 }, late: { count: 1, amount: 4400 }, collectedToday: { count: 0, amount: 0 } },
  });
  const all = await data(e, '/staff/borrowers');
  expect(all.items.map((b) => b.id)).toEqual([fine.id, late.id]); // A to Z
  expect(all.items[1]).toEqual({
    id: late.id, name: 'Late Person', mobile: late.mobile, village: 'Rampur', openLoans: 1,
    dueToday: 2200, late: { amount: 4400, count: 2, days: 14 }, penaltyDue: 100, nextDueOn: TODAY, waiting: 0,
  });
  expect(all.items[0]).toMatchObject({ dueToday: 0, late: { amount: 0, count: 0, days: 0 }, nextDueOn: addDays(TODAY, 4) });
  for (const view of ['today', 'overdue']) {
    expect((await data(e, `/staff/borrowers?view=${view}`)).items.map((b) => b.id)).toEqual([late.id]);
  }
});

test("one borrower: address, EMI, each late EMI; the same amounts as the lender's screens", async () => {
  const { owner, e, late, lateLoan } = await setup();
  await as(owner, 'post', `/loans/${lateLoan.id}/payments`, { amount: 1000, mode: 'cash' }); // part of the oldest
  const { borrower } = await data(e, `/staff/borrowers/${late.id}`);
  expect(borrower.address).toMatchObject({ line: 'House 12', city: 'Rampur' });
  const [loan] = borrower.loans;
  expect(loan).toEqual({
    id: lateLoan.id, loanNumber: lateLoan.loanNumber, kind: 'emi', frequency: 'weekly', emiAmount: 2200,
    dueToday: 2200, nextDue: { dueOn: TODAY, amount: 2200 }, late: { amount: 3400, count: 2, days: 14 },
    lateEmis: [{ dueOn: addDays(TODAY, -14), amount: 1200 }, { dueOn: addDays(TODAY, -7), amount: 2200 }],
    penaltyDue: 100, waiting: 0, waitingPenalty: 0, collectFrom: TODAY,
  });
  const forLender = (await data(owner, `/loans/${lateLoan.id}`)).loan;
  expect([loan.late.amount, loan.late.days, loan.penaltyDue, loan.nextDue.amount]).toEqual([
    forLender.overdueAmount, forLender.daysOverdue, forLender.penaltyLeft, forLender.nextDue.amount,
  ]);
  const row = (await data(owner, '/collections?view=today')).items.find((i) => i.loan.id === lateLoan.id);
  expect(loan.dueToday).toBe(row.dueToday.amount);
});

test('nothing private anywhere in the answers', async () => {
  const { owner, e, late, fine } = await setup();
  const old = await as(owner, 'post', '/loans', { // an old byaj loan too
    kind: 'byaj', borrowerId: fine.id, principal: 77777, givenOn: addDays(TODAY, -70),
    interest: { ratePercent: 2, ratePer: 'month' },
  });
  const urls = ['/staff/home', '/staff/borrowers', '/staff/borrowers?view=today', '/staff/borrowers?view=overdue', `/staff/borrowers/${late.id}`, `/staff/borrowers/${fine.id}`];
  for (const url of urls) {
    // Mobile numbers out: the made-up ones contain "10000".
    const text = JSON.stringify(await data(e, url)).replace(/"mobile":"\d+"/g, '');
    expect(text).not.toMatch(/interest|principal|profit|outstanding|kishte|total|charge|payout|percent|count"?:\s*5|aadhaar|"pan"|note|dealer|assignedTo/i);
    for (const secret of [validAadhaar(), 'ABCPE1234F', 'Private note', 'Secret loan note', '10000', '11000', '77777']) {
      expect([url, text.includes(secret)]).toEqual([url, false]);
    }
  }
  expect(old.status).toBe(201);
});

test("not assigned, moved away, deleted, another lender's: 404 and gone from the list", async () => {
  const { owner, e, late, fine, other } = await setup();
  const stranger = await createBorrower(await registerOwner());
  for (const id of [other.id, stranger.id]) {
    expect((await as(e, 'get', `/staff/borrowers/${id}`)).status).toBe(404);
  }
  expect((await as(e, 'get', '/staff/borrowers/nonsense')).status).toBe(400);
  const e2 = await createEmployee(owner);
  await assign(owner, [late.id], e2.id);
  expect((await as(e, 'get', `/staff/borrowers/${late.id}`)).status).toBe(404);
  expect((await data(e, '/staff/borrowers')).items.map((b) => b.id)).toEqual([fine.id]);
  expect((await data(e2, '/staff/borrowers')).items.map((b) => b.id)).toEqual([late.id]);
});

test('switched off: refused by the server at once, home says which are on', async () => {
  const { owner, e } = await setup();
  await as(owner, 'patch', `/employees/${e.id}`, { permissions: { overview: false, overdue: false, collectPayment: false } });
  const { home } = await data(e, '/staff/home');
  expect(home.overview).toBeNull();
  expect(home.permissions).toEqual({ overview: false, collectPayment: false, overdue: false, addBorrower: false, downloadReports: false });
  for (const view of ['today', 'overdue']) {
    const res = await as(e, 'get', `/staff/borrowers?view=${view}`);
    expect([res.status, res.body.code]).toEqual([403, 'FEATURE_OFF']);
  }
  expect((await data(e, '/staff/borrowers')).items).toHaveLength(2); // own borrowers: always
});

test('closed and cancelled loans do not count; nobody assigned = empty, not an error', async () => {
  const { owner, e, fine } = await setup();
  const loan = (await data(owner, `/borrowers/${fine.id}/loans`)).items[0];
  await as(owner, 'post', `/loans/${loan.id}/cancel`, { reason: 'Wrong loan' });
  expect((await data(e, `/staff/borrowers/${fine.id}`)).borrower).toMatchObject({ openLoans: 0, loans: [], nextDueOn: null });

  const fresh = await createEmployee(owner);
  expect((await data(fresh, '/staff/home')).home).toMatchObject({ borrowers: 0, overview: { late: { count: 0, amount: 0 } } });
  expect((await data(fresh, '/staff/borrowers')).items).toEqual([]);
});

test('a borrower with two loans: amounts added, most days late shown', async () => {
  const { owner, e, late } = await setup();
  await giveLoan(owner, late, 28); // due -21, -14, -7, today
  const { items } = await data(e, '/staff/borrowers?view=overdue');
  expect(items[0]).toMatchObject({ openLoans: 2, dueToday: 4400, late: { amount: 11000, count: 5, days: 21 } });
});
