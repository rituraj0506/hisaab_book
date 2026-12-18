/**
 * Step 2 — create loan API: POST /loans/preview, POST /loans, GET /loans/next-number.
 * Numbers match the client PDF (docs/client/Loan_Hisaab_Samjhein.pdf).
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const GIVEN = '2026-12-03';

/** Loan A from the PDF: ₹1,00,000, 18% on the loan amount, 12 monthly kishte. */
const loanA = (extra = {}) => ({
  kind: 'emi',
  principal: 100000,
  givenOn: GIVEN,
  interest: { mode: 'rate', method: 'flat', ratePercent: 18, ratePer: 'loan' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});

async function setup() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name: 'Sandeep' });
  return { owner, borrower };
}

const preview = (owner, body) =>
  api().post('/api/v1/loans/preview').set('Authorization', owner.auth).send(body);

const create = (owner, body, key) => {
  const req = api().post('/api/v1/loans').set('Authorization', owner.auth);
  if (key) req.set('Idempotency-Key', key);
  return req.send(body);
};

const listLoans = (owner) => api().get('/api/v1/loans').set('Authorization', owner.auth);

// ---------------------------------------------------------------------------
describe('POST /loans/preview', () => {
  test('loan A: EMI 9,833.33, last 9,833.37, interest 18,000, nothing saved', async () => {
    const { owner, borrower } = await setup();
    const res = await preview(owner, loanA({ borrowerId: borrower.id }));

    expect(res.status).toBe(200);
    const loan = res.body.data.loan;
    expect(loan).toMatchObject({
      kind: 'emi',
      principal: 100000,
      givenOn: GIVEN,
      interest: { mode: 'rate', method: 'flat', ratePercent: 18, ratePer: 'loan', amount: null },
      frequency: 'monthly',
      installmentCount: 12,
      installmentAmount: 9833.33,
      lastInstallmentAmount: 9833.37,
      firstDueOn: '2027-01-03',
      lastDueOn: '2027-12-03',
      closesIn: { months: 12, days: 0 },
      interestTotal: 18000,
      installmentsTotal: 118000,
      payout: 100000,
      totalOutstanding: 118000,
    });
    expect(loan.installments).toHaveLength(12);
    // status depends on today's date, so it is checked in loan_view.test.js
    expect(loan.installments[0]).toMatchObject({
      no: 1, dueOn: '2027-01-03', principal: 8333.33, interest: 1500, total: 9833.33, penalty: 0, paid: 0, due: 9833.33,
    });
    expect(loan.id).toBeUndefined();
    expect(loan.loanNumber).toBeUndefined();

    const list = await listLoans(owner);
    expect(list.body.data.items).toHaveLength(0);
  });

  test('works without a borrower (form still being filled)', async () => {
    const { owner } = await setup();
    const res = await preview(owner, loanA());
    expect(res.status).toBe(200);
    expect(res.body.data.loan.installmentAmount).toBe(9833.33);
  });

  test('processing fee 2.5% cut from payout → ₹97,500 in hand, EMIs unchanged', async () => {
    const { owner } = await setup();
    const res = await preview(owner, loanA({ charges: [{ name: 'Processing fee', percent: 2.5 }] }));
    const loan = res.body.data.loan;
    expect(loan.charges).toEqual([{ name: 'Processing fee', amount: 2500, percent: 2.5 }]);
    expect(loan.chargesTotal).toBe(2500);
    expect(loan.payout).toBe(97500);
    expect(loan.installmentAmount).toBe(9833.33);
  });

  test('charges collected separately → ₹1,00,000 in hand, ₹2,500 pending', async () => {
    const { owner } = await setup();
    const res = await preview(owner, loanA({
      charges: [{ name: 'Processing fee', amount: 2500 }], chargesCollection: 'separate',
    }));
    const loan = res.body.data.loan;
    expect(loan.payout).toBe(100000);
    expect(loan.pendingCharges).toBe(2500);
    expect(loan.totalOutstanding).toBe(120500);
  });

  test('upfront interest + fee → ₹79,500 in hand, EMI 8,333.33', async () => {
    const { owner } = await setup();
    const res = await preview(owner, loanA({
      upfrontInterest: true, charges: [{ name: 'Processing fee', percent: 2.5 }],
    }));
    const loan = res.body.data.loan;
    expect(loan.payout).toBe(79500);
    expect(loan.upfrontInterestAmount).toBe(18000);
    expect(loan.installmentAmount).toBe(8333.33);
    expect(loan.installmentsTotal).toBe(100000);
  });

  test('reducing 2% per month → EMI 9,455.96, interest 13,471.53', async () => {
    const { owner } = await setup();
    const res = await preview(owner, loanA({
      interest: { mode: 'rate', method: 'reducing', ratePercent: 2, ratePer: 'month' },
    }));
    const loan = res.body.data.loan;
    expect(loan.interest.method).toBe('reducing');
    expect(loan.installmentAmount).toBe(9455.96);
    expect(loan.lastInstallmentAmount).toBe(9455.97);
    expect(loan.interestTotal).toBe(13471.53);
  });

  test('fixed interest amount ₹15,000', async () => {
    const { owner } = await setup();
    const res = await preview(owner, loanA({ interest: { mode: 'amount', amount: 15000 } }));
    expect(res.body.data.loan).toMatchObject({
      interest: { mode: 'amount', amount: 15000, ratePercent: null },
      installmentAmount: 9583.33,
      lastInstallmentAmount: 9583.37,
    });
  });

  test('one-time: ₹50,000 at 2% per month, 3 Dec → 3 Mar = ₹53,000', async () => {
    const { owner } = await setup();
    const res = await preview(owner, {
      kind: 'one_time',
      principal: 50000,
      givenOn: GIVEN,
      dueOn: '2027-03-03',
      interest: { mode: 'rate', ratePercent: 2, ratePer: 'month' },
    });
    expect(res.status).toBe(200);
    expect(res.body.data.loan).toMatchObject({
      kind: 'one_time', installmentCount: 1, installmentAmount: 53000, lastDueOn: '2027-03-03',
      frequency: null,
    });
  });

  test('daily skipping Sunday keeps the chosen days', async () => {
    const { owner } = await setup();
    const res = await preview(owner, loanA({
      emi: { count: 4, frequency: 'daily', weekdays: [6, 1, 2, 3, 4, 5, 1] },
    }));
    const loan = res.body.data.loan;
    expect(loan.weekdays).toEqual([1, 2, 3, 4, 5, 6]);
    expect(loan.installments.map((k) => k.dueOn)).toEqual(['2026-12-04', '2026-12-05', '2026-12-07', '2026-12-08']);
  });

  test('byaj: ₹50,000 at 2% per month → ₹1,000 a month', async () => {
    const { owner } = await setup();
    const res = await preview(owner, {
      kind: 'byaj', principal: 50000, givenOn: GIVEN, interest: { ratePercent: 2 },
    });
    expect(res.status).toBe(200);
    expect(res.body.data.loan).toMatchObject({
      kind: 'byaj', ratePercent: 2, ratePeriod: 'month', interestType: 'reducing', monthlyInterest: 1000,
    });
  });

  test("another owner's borrower → 404", async () => {
    const { borrower } = await setup();
    const other = await registerOwner();
    const res = await preview(other, loanA({ borrowerId: borrower.id }));
    expect(res.status).toBe(404);
  });

  test.each([
    ['unknown kind', { kind: 'gold' }, 'body.kind'],
    ['kisht count missing', { emi: { frequency: 'monthly' } }, 'body.emi.count'],
    ['frequency missing', { emi: { count: 3 } }, 'body.emi.frequency'],
    ['rate missing', { interest: { mode: 'rate', ratePer: 'month' } }, 'body.interest.ratePercent'],
    ['rate per missing', { interest: { mode: 'rate', ratePercent: 2 } }, 'body.interest.ratePer'],
    ['amount missing', { interest: { mode: 'amount' } }, 'body.interest.amount'],
    ['rate above 100%', { interest: { mode: 'rate', ratePercent: 101, ratePer: 'month' } }, 'body.interest.ratePercent'],
    ['3 decimals', { principal: 100.123 }, 'body.principal'],
    ['zero amount', { principal: 0 }, 'body.principal'],
    ['future date', { givenOn: '2999-01-01' }, 'body.givenOn'],
    ['not a date', { givenOn: '2026-02-30' }, 'body.givenOn'],
    ['charge with amount and %', { charges: [{ name: 'Fee', amount: 10, percent: 1 }] }, 'body.charges.0'],
    ['charge without name', { charges: [{ amount: 10 }] }, 'body.charges.0.name'],
    ['negative penalty', { penalty: { amount: -1 } }, 'body.penalty.amount'],
    ['grace days too many', { penalty: { amount: 10, graceDays: 61 } }, 'body.penalty.graceDays'],
    ['too many kishte', { emi: { count: 521, frequency: 'weekly' } }, 'body.emi.count'],
  ])('400 field error: %s', async (_name, extra, field) => {
    const { owner } = await setup();
    const res = await preview(owner, loanA(extra));
    expect(res.status).toBe(400);
    expect(res.body.errors.map((e) => e.field)).toContain(field);
  });

  test.each([
    ['reducing on the loan amount', { interest: { mode: 'rate', method: 'reducing', ratePercent: 18, ratePer: 'loan' } }, 'Reducing interest needs'],
    ['charges eat the whole loan', { charges: [{ name: 'Fee', amount: 100000 }] }, 'less than the loan amount'],
    ['daily kisht above 365', { emi: { count: 366, frequency: 'daily' } }, 'At most 365'],
    ['first kisht before loan date', { emi: { count: 2, frequency: 'monthly', firstDueOn: '2026-12-01' } }, 'after the loan date'],
    ['no collection day', { emi: { count: 2, frequency: 'daily', weekdays: [] } }, 'at least one'],
    ['upfront with reducing', { upfrontInterest: true, interest: { mode: 'rate', method: 'reducing', ratePercent: 2, ratePer: 'month' } }, 'only for flat'],
  ])('400 with a clear message: %s', async (_name, extra, message) => {
    const { owner } = await setup();
    const res = await preview(owner, loanA(extra));
    expect(res.status).toBe(400);
    expect(res.body.message).toContain(message);
  });

  test('one-time due date before the loan date → 400', async () => {
    const { owner } = await setup();
    const res = await preview(owner, {
      kind: 'one_time', principal: 1000, givenOn: GIVEN, dueOn: '2026-12-01',
      interest: { mode: 'none' },
    });
    expect(res.status).toBe(400);
    expect(res.body.message).toContain('after the loan date');
  });

  test('without a token → 401', async () => {
    const res = await api().post('/api/v1/loans/preview').send(loanA());
    expect(res.status).toBe(401);
  });
});

// ---------------------------------------------------------------------------
describe('POST /loans (create)', () => {
  test('saves loan A with Loan-1, schedule and borrower; preview and create agree', async () => {
    const { owner, borrower } = await setup();
    const body = loanA({
      borrowerId: borrower.id,
      charges: [{ name: 'Processing fee', percent: 2.5 }],
      penalty: { amount: 590, graceDays: 3 },
      note: 'Shop stock',
    });
    const pre = (await preview(owner, body)).body.data.loan;
    const res = await create(owner, body);

    expect(res.status).toBe(201);
    const loan = res.body.data.loan;
    expect(loan.loanNumber).toBe('Loan-1');
    expect(loan.status).toBe('active');
    expect(loan.borrower).toMatchObject({ id: borrower.id, name: 'Sandeep' });
    expect(loan.penalty).toEqual({ amount: 590, graceDays: 3 });
    expect(loan.note).toBe('Shop stock');
    // Everything the review screen showed is exactly what got saved.
    for (const key of ['installments', 'interestTotal', 'installmentsTotal', 'payout', 'charges', 'closesIn', 'firstDueOn', 'lastDueOn']) {
      expect(loan[key]).toEqual(pre[key]);
    }
  });

  test('loan numbers count up per lender, separately for each lender', async () => {
    const { owner, borrower } = await setup();
    const other = await registerOwner();
    const otherBorrower = await createBorrower(other);

    expect((await create(owner, loanA({ borrowerId: borrower.id }))).body.data.loan.loanNumber).toBe('Loan-1');
    expect((await create(owner, loanA({ borrowerId: borrower.id }))).body.data.loan.loanNumber).toBe('Loan-2');
    expect((await create(other, loanA({ borrowerId: otherBorrower.id }))).body.data.loan.loanNumber).toBe('Loan-1');
  });

  test('lender can type a loan number; a used one → 409 LOAN_NUMBER_TAKEN', async () => {
    const { owner, borrower } = await setup();
    const first = await create(owner, loanA({ borrowerId: borrower.id, loanNumber: 'Gold/7' }));
    expect(first.status).toBe(201);
    expect(first.body.data.loan.loanNumber).toBe('Gold/7');

    const again = await create(owner, loanA({ borrowerId: borrower.id, loanNumber: 'Gold/7' }));
    expect(again.status).toBe(409);
    expect(again.body.code).toBe('LOAN_NUMBER_TAKEN');
  });

  test('auto numbers skip a number the lender typed by hand', async () => {
    const { owner, borrower } = await setup();
    await create(owner, loanA({ borrowerId: borrower.id, loanNumber: 'Loan-2' }));
    const a = await create(owner, loanA({ borrowerId: borrower.id }));
    const b = await create(owner, loanA({ borrowerId: borrower.id }));
    expect([a.body.data.loan.loanNumber, b.body.data.loan.loanNumber]).toEqual(['Loan-1', 'Loan-3']);
  });

  test('GET /loans/next-number shows the number the form will use', async () => {
    const { owner, borrower } = await setup();
    const next = () => api().get('/api/v1/loans/next-number').set('Authorization', owner.auth);
    expect((await next()).body.data.loanNumber).toBe('Loan-1');
    await create(owner, loanA({ borrowerId: borrower.id, loanNumber: 'Loan-1' }));
    expect((await next()).body.data.loanNumber).toBe('Loan-2');
    await create(owner, loanA({ borrowerId: borrower.id }));
    expect((await next()).body.data.loanNumber).toBe('Loan-3');
  });

  test('double tap: same Idempotency-Key gives the same loan, only one saved', async () => {
    const { owner, borrower } = await setup();
    const body = loanA({ borrowerId: borrower.id });
    const first = await create(owner, body, 'tap-123456789');
    const second = await create(owner, body, 'tap-123456789');

    expect(first.status).toBe(201);
    expect(second.status).toBe(200);
    expect(second.body.message).toBe('Loan already created');
    expect(second.body.data.loan.id).toBe(first.body.data.loan.id);
    expect((await listLoans(owner)).body.data.items).toHaveLength(1);
  });

  test('two taps at the same moment still make one loan', async () => {
    const { owner, borrower } = await setup();
    const body = loanA({ borrowerId: borrower.id });
    const [a, b] = await Promise.all([
      create(owner, body, 'race-123456789'),
      create(owner, body, 'race-123456789'),
    ]);
    expect(a.body.data.loan.id).toBe(b.body.data.loan.id);
    expect((await listLoans(owner)).body.data.items).toHaveLength(1);
  });

  test('different keys make different loans; key is per lender', async () => {
    const { owner, borrower } = await setup();
    await create(owner, loanA({ borrowerId: borrower.id }), 'key-aaaaaaaa');
    await create(owner, loanA({ borrowerId: borrower.id }), 'key-bbbbbbbb');
    expect((await listLoans(owner)).body.data.items).toHaveLength(2);

    const other = await registerOwner();
    const ob = await createBorrower(other);
    const res = await create(other, loanA({ borrowerId: ob.id }), 'key-aaaaaaaa');
    expect(res.status).toBe(201);
  });

  test('Idempotency-Key too short → 400', async () => {
    const { owner, borrower } = await setup();
    const res = await create(owner, loanA({ borrowerId: borrower.id }), 'abc');
    expect(res.status).toBe(400);
  });

  test('borrowerId is required to save', async () => {
    const { owner } = await setup();
    const res = await create(owner, loanA());
    expect(res.status).toBe(400);
    expect(res.body.errors.map((e) => e.field)).toContain('body.borrowerId');
  });

  test("another owner's borrower → 404; nothing saved", async () => {
    const { borrower } = await setup();
    const other = await registerOwner();
    const res = await create(other, loanA({ borrowerId: borrower.id }));
    expect(res.status).toBe(404);
    expect((await listLoans(other)).body.data.items).toHaveLength(0);
  });

  test('a deleted (archived) borrower cannot get a loan', async () => {
    const { owner, borrower } = await setup();
    // a borrower with no loans is erased on delete; give an old closed byaj loan first is not
    // possible yet, so an erased borrower stands in: 404 either way
    await api().delete(`/api/v1/borrowers/${borrower.id}`).set('Authorization', owner.auth);
    const res = await create(owner, loanA({ borrowerId: borrower.id }));
    expect(res.status).toBe(404);
  });

  test('a forged ownerId in the body is ignored', async () => {
    const { owner, borrower } = await setup();
    const other = await registerOwner();
    const res = await create(owner, loanA({ borrowerId: borrower.id, ownerId: other.user.id }));
    expect(res.status).toBe(201);
    expect((await listLoans(other)).body.data.items).toHaveLength(0);
    expect((await listLoans(owner)).body.data.items).toHaveLength(1);
  });

  test('byaj loan in the new shape, with a penalty', async () => {
    const { owner, borrower } = await setup();
    const res = await create(owner, {
      kind: 'byaj', borrowerId: borrower.id, principal: 50000, givenOn: GIVEN,
      interest: { ratePercent: 2, ratePer: 'month', method: 'flat' }, penalty: { amount: 100 },
    });
    expect(res.status).toBe(201);
    expect(res.body.data.loan).toMatchObject({
      kind: 'byaj', interestType: 'flat', monthlyInterest: 1000, penalty: { amount: 100, graceDays: 0 },
    });
  });
});

// ---------------------------------------------------------------------------
describe('saved loans: read back, list, borrower totals, no edit or delete', () => {
  test('GET /loans/:id has the schedule; the list leaves it out', async () => {
    const { owner, borrower } = await setup();
    const id = (await create(owner, loanA({ borrowerId: borrower.id }))).body.data.loan.id;

    const one = await api().get(`/api/v1/loans/${id}`).set('Authorization', owner.auth);
    expect(one.status).toBe(200);
    expect(one.body.data.loan.installments).toHaveLength(12);

    const list = await listLoans(owner);
    expect(list.body.data.items[0].installments).toBeUndefined();
    expect(list.body.data.items[0].installmentAmount).toBe(9833.33);
  });

  test('borrower totals include EMI loans (₹1,18,000 still to collect)', async () => {
    const { owner, borrower } = await setup();
    await create(owner, loanA({ borrowerId: borrower.id }));
    const res = await api().get(`/api/v1/borrowers/${borrower.id}`).set('Authorization', owner.auth);
    expect(res.body.data.borrower.loans).toEqual({ activeCount: 1, totalOutstanding: 118000 });
  });

  test('a borrower with an EMI loan cannot be deleted', async () => {
    const { owner, borrower } = await setup();
    await create(owner, loanA({ borrowerId: borrower.id }));
    const res = await api().delete(`/api/v1/borrowers/${borrower.id}`).set('Authorization', owner.auth);
    expect(res.status).toBe(409);
  });

  // P8, 18 Dec 2026: a loan can be corrected only with a whole valid form and only while no money
  // has touched it (tests/loan_correct.test.js). No partial edit, no delete.
  test('no partial edit or delete of a saved loan (P8)', async () => {
    const { owner, borrower } = await setup();
    const id = (await create(owner, loanA({ borrowerId: borrower.id }))).body.data.loan.id;
    const patch = await api().patch(`/api/v1/loans/${id}`).set('Authorization', owner.auth).send({ principal: 1 });
    const put = await api().put(`/api/v1/loans/${id}`).set('Authorization', owner.auth).send({ principal: 1 });
    const del = await api().delete(`/api/v1/loans/${id}`).set('Authorization', owner.auth);
    expect([patch.status, put.status, del.status]).toEqual([404, 400, 404]);

    const after = await api().get(`/api/v1/loans/${id}`).set('Authorization', owner.auth);
    expect(after.body.data.loan.principal).toBe(100000);
  });
});
