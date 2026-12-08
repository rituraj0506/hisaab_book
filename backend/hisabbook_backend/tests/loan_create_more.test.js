/**
 * Module 3 (give loan) — deeper checks on top of loan_create / loan_engine / loan_types_offered:
 * money rules on many random loans (preview = saved, kishte add up, payout, ledger),
 * month-end dates, edge amounts, loan numbers, and a retry after changing the form.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const Transaction = require('../src/modules/transactions/transaction.model');
const Loan = require('../src/modules/loans/loan.model');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const preview = (o, body) => api().post('/api/v1/loans/preview').set('Authorization', o.auth).send(body);
const create = (o, body, key) => {
  const req = api().post('/api/v1/loans').set('Authorization', o.auth);
  if (key) req.set('Idempotency-Key', key);
  return req.send(body);
};
const paise = (r) => Math.round(r * 100);
const sumPaise = (rows, f) => rows.reduce((s, k) => s + paise(k[f]), 0);

async function setup() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner);
  return { owner, borrower };
}

const emi = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 12000,
  givenOn: '2026-06-15',
  interest: { mode: 'rate', ratePercent: 12, ratePer: 'loan' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});

/** Small seeded random numbers, so a failure can be repeated. */
function rng(seed) {
  let s = seed;
  return () => {
    s = (s * 1103515245 + 12345) % 2147483648;
    return s / 2147483648;
  };
}

describe('money rules on 30 random loans', () => {
  test('preview = saved; kishte add up; payout and ledger right; dates in order', async () => {
    const { owner, borrower } = await setup();
    const r = rng(42);
    const pick = (arr) => arr[Math.floor(r() * arr.length)];
    for (let i = 0; i < 30; i += 1) {
      const kind = pick(['emi', 'emi', 'one_time']);
      const principal = Math.round((500 + r() * 300000) * 100) / 100;
      const mode = pick(['rate', 'rate', 'amount']);
      const interest = mode === 'rate'
        ? { mode, ratePercent: Math.round(r() * 3000) / 100, ratePer: pick(['loan', 'year', 'month', 'week']) }
        : { mode, amount: Math.round(r() * principal * 30) / 100 };
      const upfront = r() < 0.3;
      const charges = r() < 0.5 ? [{ name: 'Fee', percent: Math.round(r() * 300) / 100 }] : [];
      const body = {
        kind,
        borrowerId: borrower.id,
        principal,
        givenOn: pick(['2026-01-31', '2026-02-28', '2026-06-15', '2026-03-30']),
        interest,
        upfrontInterest: upfront,
        charges,
        chargesCollection: pick(['deduct', 'separate']),
      };
      if (kind === 'emi') {
        const frequency = pick(['daily', 'weekly', 'monthly']);
        body.emi = { frequency, count: 1 + Math.floor(r() * (frequency === 'daily' ? 100 : 24)) };
      } else {
        body.dueOn = pick(['2026-08-01', '2026-12-31', '2027-03-15']);
      }
      const label = JSON.stringify(body);

      const pv = await preview(owner, body);
      if (pv.status !== 200) {
        // Only a clear 400 is allowed (e.g. upfront + charges eat the loan).
        expect([pv.status, label]).toEqual([400, label]);
        continue;
      }
      const res = await create(owner, body);
      expect([res.status, label]).toEqual([201, label]);
      const saved = res.body.data.loan;
      const p = pv.body.data.loan;

      // Same maths on the review screen and in the saved loan.
      for (const f of ['principal', 'payout', 'interestTotal', 'installmentsTotal', 'upfrontInterestAmount',
        'chargesTotal', 'pendingCharges', 'installmentCount', 'firstDueOn', 'lastDueOn']) {
        expect([f, saved[f], label]).toEqual([f, p[f], label]);
      }
      const ks = saved.installments;
      // Kishte: principal parts = loan amount; totals = principal + interest part; no 0 kisht.
      expect([sumPaise(ks, 'principal'), label]).toEqual([paise(principal), label]);
      expect([sumPaise(ks, 'total'), label]).toEqual([paise(saved.installmentsTotal), label]);
      expect(sumPaise(ks, 'interest') + paise(saved.upfrontInterestAmount)).toBe(paise(saved.interestTotal));
      for (const k of ks) expect(paise(k.total)).toBeGreaterThan(0);
      // Dates strictly after the loan date and in order.
      expect(ks[0].dueOn > body.givenOn).toBe(true);
      for (let j = 1; j < ks.length; j += 1) expect(ks[j].dueOn > ks[j - 1].dueOn).toBe(true);
      // In hand = loan − upfront interest − charges cut.
      const cut = body.chargesCollection === 'deduct' ? paise(saved.chargesTotal) : 0;
      expect(paise(saved.payout)).toBe(paise(principal) - paise(saved.upfrontInterestAmount) - cut);
      // Ledger: one money-out entry of the payout.
      const tx = await Transaction.find({ loanId: saved.id }).lean();
      expect(tx).toHaveLength(1);
      expect(tx[0].amountPaise).toBe(paise(saved.payout));
    }
  }, 180000);
});

describe('month-end dates', () => {
  // BUG-9 (fixed): given on the 29th–31st, the first kisht fell on a short month (28 Feb)
  // and every later kisht then stayed on the 28th instead of going back to the 31st / 30th.
  test.each([
    ['2026-01-31', ['2026-02-28', '2026-03-31', '2026-04-30', '2026-05-31']],
    ['2026-01-30', ['2026-02-28', '2026-03-30', '2026-04-30', '2026-05-30']],
    ['2026-01-29', ['2026-02-28', '2026-03-29', '2026-04-29', '2026-05-29']],
  ])('given %s, monthly kishte keep the day of the loan date (BUG-9)', async (givenOn, dates) => {
    const { owner, borrower } = await setup();
    const res = await preview(owner, emi(borrower.id, { givenOn, emi: { count: 4, frequency: 'monthly' } }));
    expect(res.body.data.loan.installments.map((k) => k.dueOn)).toEqual(dates);
  });

  test('a first kisht date chosen by hand keeps its own day', async () => {
    const { owner, borrower } = await setup();
    const res = await preview(owner, emi(borrower.id, {
      givenOn: '2026-01-10', emi: { count: 3, frequency: 'monthly', firstDueOn: '2026-02-05' },
    }));
    expect(res.body.data.loan.installments.map((k) => k.dueOn)).toEqual(['2026-02-05', '2026-03-05', '2026-04-05']);
  });
});

describe('edge amounts and inputs', () => {
  test('₹1 in 2 kishte works; ₹0.01 in 2 kishte is refused with a clear message', async () => {
    const { owner, borrower } = await setup();
    const ok = await preview(owner, emi(borrower.id, { principal: 1, interest: { mode: 'amount', amount: 0 }, emi: { count: 2, frequency: 'monthly' } }));
    expect(ok.status).toBe(200);
    expect(ok.body.data.loan.installments.map((k) => k.total)).toEqual([0.5, 0.5]);
    const tiny = await preview(owner, emi(borrower.id, { principal: 0.01, emi: { count: 2, frequency: 'monthly' } }));
    expect(tiny.status).toBe(400);
    expect(tiny.body.message).toContain('too small');
  });

  test('₹10 crore, 240 monthly kishte at 5% a month: exact, no overflow', async () => {
    const { owner, borrower } = await setup();
    const res = await create(owner, emi(borrower.id, {
      principal: 100000000, givenOn: '2026-01-01',
      interest: { mode: 'rate', ratePercent: 5, ratePer: 'month' }, emi: { count: 240, frequency: 'monthly' },
    }));
    expect(res.status).toBe(201);
    const l = res.body.data.loan;
    expect(l.interestTotal).toBe(1200000000); // 5% × 240 months × 10 crore
    expect(sumPaise(l.installments, 'principal')).toBe(10000000000);
    expect((await preview(owner, emi(borrower.id, { principal: 100000000.01 }))).status).toBe(400);
  });

  test('0% interest is allowed (interest-free loan)', async () => {
    const { owner, borrower } = await setup();
    const res = await create(owner, emi(borrower.id, { interest: { mode: 'rate', ratePercent: 0, ratePer: 'loan' } }));
    expect(res.status).toBe(201);
    expect(res.body.data.loan.interestTotal).toBe(0);
    expect(res.body.data.loan.installmentsTotal).toBe(12000);
  });

  test.each([
    ['100% charge cut from the loan', { charges: [{ name: 'Fee', percent: 100 }] }],
    ['upfront interest equal to the loan', { upfrontInterest: true, interest: { mode: 'rate', ratePercent: 100, ratePer: 'loan' } }],
    ['upfront + charges more than the loan', { upfrontInterest: true, interest: { mode: 'rate', ratePercent: 60, ratePer: 'loan' }, charges: [{ name: 'Fee', percent: 50 }] }],
    ['same charge name twice', { charges: [{ name: 'Fee', amount: 10 }, { name: 'fee', amount: 20 }] }],
    ['11 charges', { charges: Array.from({ length: 11 }, (_, i) => ({ name: `C${i}`, amount: 1 })) }],
    ['one-time due on the loan date', { kind: 'one_time', emi: undefined, dueOn: '2026-06-15' }],
    ['first kisht on the loan date', { emi: { count: 2, frequency: 'monthly', firstDueOn: '2026-06-15' } }],
    ['monthly 241 kishte', { emi: { count: 241, frequency: 'monthly' } }],
    ['kisht count 2.5', { emi: { count: 2.5, frequency: 'monthly' } }],
    ['note of 501', { note: 'n'.repeat(501) }],
    ['loan number with #', { loanNumber: 'L#1' }],
    ['loan number of 21', { loanNumber: 'L'.repeat(21) }],
    ['amount as text', { principal: '12000' }],
    ['negative amount', { principal: -5 }],
  ])('%s → 400, nothing saved', async (_l, change) => {
    const { owner, borrower } = await setup();
    const res = await create(owner, emi(borrower.id, change));
    expect(res.status).toBe(400);
    expect(await Loan.countDocuments()).toBe(0);
    expect(await Transaction.countDocuments()).toBe(0);
  });

  test('daily: repeated weekdays are fine; weekdays on a monthly loan are ignored', async () => {
    const { owner, borrower } = await setup();
    const d = await create(owner, emi(borrower.id, { emi: { count: 5, frequency: 'daily', weekdays: [1, 1, 2] } }));
    expect(d.status).toBe(201);
    expect(d.body.data.loan.weekdays).toEqual([1, 2]);
    const m = await create(owner, emi(borrower.id, { emi: { count: 2, frequency: 'monthly', weekdays: [1] } }));
    expect(m.status).toBe(201);
    expect(m.body.data.loan.weekdays).toBeNull();
  });

  test('a loan dated years back is accepted (old book entry) and is late at once', async () => {
    const { owner, borrower } = await setup();
    const res = await create(owner, emi(borrower.id, { givenOn: '2020-01-01', emi: { count: 3, frequency: 'monthly' } }));
    expect(res.status).toBe(201);
    expect(res.body.data.loan.overdueCount).toBe(3);
  });
});

describe('loan numbers', () => {
  test('a typed number is trimmed; another lender may use the same number', async () => {
    const { owner, borrower } = await setup();
    const res = await create(owner, emi(borrower.id, { loanNumber: '  RK-7 ' }));
    expect(res.body.data.loan.loanNumber).toBe('RK-7');
    const other = await setup();
    expect((await create(other.owner, emi(other.borrower.id, { loanNumber: 'RK-7' }))).status).toBe(201);
  });

  test('two loans at the same moment get different auto numbers', async () => {
    const { owner, borrower } = await setup();
    const res = await Promise.all(Array.from({ length: 5 }, () => create(owner, emi(borrower.id))));
    const numbers = res.map((x) => x.body.data.loan.loanNumber);
    expect(new Set(numbers).size).toBe(5);
  });
});

describe('retry after changing the form', () => {
  // BUG-8 (fixed): the app keeps one Idempotency-Key for the whole form. If the first Save
  // timed out but was saved, and the lender then changed the amount (or borrower) and saved
  // again, the server returned the OLD loan as if the new one was saved.
  test('same key with different details is refused, not answered with the old loan (BUG-8)', async () => {
    const { owner, borrower } = await setup();
    const first = await create(owner, emi(borrower.id, { principal: 10000 }), 'form-123456789');
    expect(first.status).toBe(201);
    const second = await create(owner, emi(borrower.id, { principal: 20000 }), 'form-123456789');
    expect(second.status).toBe(409);
    expect(second.body.code).toBe('LOAN_ALREADY_SAVED');
    expect(second.body.message).toContain(first.body.data.loan.loanNumber);
    expect(await Loan.countDocuments()).toBe(1);
    // The exact same details again is still a harmless retry.
    const again = await create(owner, emi(borrower.id, { principal: 10000 }), 'form-123456789');
    expect(again.status).toBe(200);
  });

  test('same key, another borrower → 409 too; the message names the saved loan and amount', async () => {
    const { owner, borrower } = await setup();
    const other = await createBorrower(owner, { name: 'Other' });
    const first = await create(owner, emi(borrower.id, { principal: 15000.5 }), 'form-abcdefghij');
    const res = await create(owner, emi(other.id, { principal: 15000.5 }), 'form-abcdefghij');
    expect(res.status).toBe(409);
    expect(res.body.message).toBe(`${first.body.data.loan.loanNumber} for ₹15,000.5 was already saved a moment ago. Check Loans before adding again.`);
    expect(res.body.data.loanId).toBe(first.body.data.loan.id);
  });

  test('same details in another key order still count as the same loan', async () => {
    const { owner, borrower } = await setup();
    const body = emi(borrower.id);
    const reordered = Object.fromEntries(Object.entries(body).reverse());
    expect((await create(owner, body, 'order-123456789')).status).toBe(201);
    expect((await create(owner, reordered, 'order-123456789')).status).toBe(200);
  });

  test('loans saved before this change (no fingerprint) still replay as before', async () => {
    const { owner, borrower } = await setup();
    await create(owner, emi(borrower.id), 'old-1234567890');
    await Loan.updateMany({}, { $unset: { idempotencyFingerprint: 1 } });
    expect((await create(owner, emi(borrower.id, { principal: 999 }), 'old-1234567890')).status).toBe(200);
  });

  test('two taps at the same moment with different details: one loan, the other 409', async () => {
    const { owner, borrower } = await setup();
    const [a, b] = await Promise.all([
      create(owner, emi(borrower.id, { principal: 1000 }), 'race-123456789'),
      create(owner, emi(borrower.id, { principal: 2000 }), 'race-123456789'),
    ]);
    expect([a.status, b.status].sort()).toEqual([201, 409]);
    expect(await Loan.countDocuments()).toBe(1);
  });
});
