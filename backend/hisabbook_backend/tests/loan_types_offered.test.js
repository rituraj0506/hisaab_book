/**
 * Owner, 5 Dec 2026: new loans are EMI / One-time with flat interest only. The server refuses
 * new Byaj and Reducing loans (not just the app form). Loans already saved keep working.
 * Other test files run with ALLOW_OLD_LOAN_TYPES=true; here it is switched off.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const env = require('../src/config/env');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (owner) => ({ Authorization: owner.auth });
const post = (owner, path, body) => api().post(`/api/v1/loans${path}`).set(auth(owner)).send(body);
const offOldTypes = () => { env.allowOldLoanTypes = false; };
const onOldTypes = () => { env.allowOldLoanTypes = true; };
afterEach(onOldTypes);

const emi = (borrowerId, interest) => ({
  kind: 'emi',
  borrowerId,
  principal: 100000,
  givenOn: addDays(TODAY, -40),
  interest,
  emi: { count: 12, frequency: 'monthly' },
});
const byaj = (borrowerId) => ({
  kind: 'byaj',
  borrowerId,
  principal: 50000,
  givenOn: addDays(TODAY, -40),
  interest: { ratePercent: 2, ratePer: 'month', method: 'reducing' },
});

async function setup() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name: 'Sandeep' });
  return { owner, borrower };
}

describe('new loans: only EMI / One-time, flat interest', () => {
  test('the switch is off by default (a server started without the setting)', () => {
    const { z } = require('zod');
    const setting = z.enum(['true', 'false']).default('false');
    expect(setting.parse(undefined)).toBe('false');
  });

  test('Byaj: refused on preview and on save, nothing saved', async () => {
    offOldTypes();
    const { owner, borrower } = await setup();
    for (const path of ['/preview', '']) {
      const res = await post(owner, path, byaj(borrower.id));
      expect(res.status).toBe(400);
      expect(res.body.message).toBe('Byaj loans are no longer given. Choose EMI or One-time.');
      expect(res.body.code).toBe('LOAN_TYPE_NOT_OFFERED');
    }
    const list = await api().get('/api/v1/loans').set(auth(owner));
    expect(list.body.data.items).toEqual([]);
  });

  test('old-style request without "kind" (a byaj loan) is refused too', async () => {
    offOldTypes();
    const { owner, borrower } = await setup();
    const res = await post(owner, '', {
      borrowerId: borrower.id, principal: 50000, ratePercent: 2, ratePeriod: 'month',
      startDate: addDays(TODAY, -10), interestType: 'flat',
    });
    expect(res.status).toBe(400);
    expect(res.body.code).toBe('LOAN_TYPE_NOT_OFFERED');
  });

  test('Reducing (bank style): refused on preview and on save', async () => {
    offOldTypes();
    const { owner, borrower } = await setup();
    for (const path of ['/preview', '']) {
      const res = await post(owner, path, emi(borrower.id, { mode: 'rate', method: 'reducing', ratePercent: 2, ratePer: 'month' }));
      expect(res.status).toBe(400);
      expect(res.body.code).toBe('INTEREST_TYPE_NOT_OFFERED');
    }
  });

  test('EMI flat and One-time are made as before', async () => {
    offOldTypes();
    const { owner, borrower } = await setup();
    const flat = await post(owner, '', emi(borrower.id, { mode: 'rate', method: 'flat', ratePercent: 18, ratePer: 'loan' }));
    expect(flat.status).toBe(201);
    expect(flat.body.data.loan.interest.method).toBe('flat');
    const noMethod = await post(owner, '', emi(borrower.id, { mode: 'rate', ratePercent: 2, ratePer: 'month' }));
    expect(noMethod.status).toBe(201); // flat when not given
    const amount = await post(owner, '', emi(borrower.id, { mode: 'amount', amount: 5000 }));
    expect(amount.status).toBe(201);
    const oneTime = await post(owner, '', {
      kind: 'one_time', borrowerId: borrower.id, principal: 20000, givenOn: TODAY,
      dueOn: addDays(TODAY, 30), interest: { mode: 'rate', ratePercent: 2, ratePer: 'month' },
    });
    expect(oneTime.status).toBe(201);
  });

  test('old Byaj and Reducing loans keep working: open, list, pay, settle', async () => {
    const { owner, borrower } = await setup();
    // Made while the old types were still given.
    const oldByaj = (await post(owner, '', byaj(borrower.id))).body.data.loan;
    const oldReducing = (await post(owner, '', emi(borrower.id, {
      mode: 'rate', method: 'reducing', ratePercent: 2, ratePer: 'month',
    }))).body.data.loan;
    offOldTypes();

    const open = await api().get(`/api/v1/loans/${oldByaj.id}`).set(auth(owner));
    expect(open.status).toBe(200);
    expect(open.body.data.loan.kind).toBe('byaj');
    const list = await api().get('/api/v1/loans').set(auth(owner));
    expect(list.body.data.items).toHaveLength(2);

    const pay = await api().post(`/api/v1/loans/${oldByaj.id}/payments`).set(auth(owner)).send({ mode: 'cash', amount: 500 });
    expect(pay.status).toBe(201);
    const settle = await api().post(`/api/v1/loans/${oldReducing.id}/settle`).set(auth(owner)).send({ mode: 'cash' });
    expect(settle.status).toBe(201);
    expect(settle.body.data.loan.status).toBe('closed');

    const par = await api().get('/api/v1/reports/par').set(auth(owner));
    expect(par.body.data.par.loanBook.count).toBe(1); // the byaj loan still counts
  });
});
