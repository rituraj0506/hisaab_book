const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { interestPaise, daysBetween } = require('../src/modules/loans/loan.service');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const START = '2026-11-01';

async function createLoan(owner, borrowerId, overrides = {}) {
  const res = await api()
    .post('/api/v1/loans')
    .set('Authorization', owner.auth)
    .send({ borrowerId, principal: 50000, ratePercent: 2, startDate: START, ...overrides });
  return res;
}

async function setup() {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name: 'Rakesh Kumar' });
  return { owner, borrower };
}

const getLoan = (owner, id, asOf) =>
  api()
    .get(`/api/v1/loans/${id}${asOf ? `?asOf=${asOf}` : ''}`)
    .set('Authorization', owner.auth);

describe('interest maths (unit)', () => {
  const rs50k = 5000000; // ₹50,000 in paise

  test('₹50,000 @ 2% per month for 30 days = ₹1,000', () => {
    expect(interestPaise({ basePaise: rs50k, rateBps: 200, ratePeriod: 'month', days: 30 })).toBe(100000);
  });

  test('₹50,000 @ 2% per month for 45 days = ₹1,500 (day-wise)', () => {
    expect(interestPaise({ basePaise: rs50k, rateBps: 200, ratePeriod: 'month', days: 45 })).toBe(150000);
  });

  test('₹50,000 @ 2% per month for 365 days = ₹12,166.67 (rounded to the paisa)', () => {
    expect(interestPaise({ basePaise: rs50k, rateBps: 200, ratePeriod: 'month', days: 365 })).toBe(1216667);
  });

  test('₹50,000 @ 5% per month for 360 days = ₹30,000 (matches the plan document)', () => {
    expect(interestPaise({ basePaise: rs50k, rateBps: 500, ratePeriod: 'month', days: 360 })).toBe(3000000);
  });

  test('24% per year equals 2% per month', () => {
    expect(interestPaise({ basePaise: rs50k, rateBps: 2400, ratePeriod: 'year', days: 30 })).toBe(100000);
  });

  test('1.5% per month on ₹25,000 for 1 day = ₹12.50', () => {
    expect(interestPaise({ basePaise: 2500000, rateBps: 150, ratePeriod: 'month', days: 1 })).toBe(1250);
  });

  test('zero days gives zero interest', () => {
    expect(interestPaise({ basePaise: rs50k, rateBps: 200, ratePeriod: 'month', days: 0 })).toBe(0);
  });

  test('very large amounts stay exact (no floating-point drift)', () => {
    // ₹10 crore @ 3% per month for 10 years
    expect(interestPaise({ basePaise: 10000000000, rateBps: 300, ratePeriod: 'month', days: 3650 })).toBe(36500000000);
  });

  test('daysBetween counts calendar days and never goes negative', () => {
    const d = (s) => new Date(`${s}T00:00:00Z`);
    expect(daysBetween(d('2026-11-01'), d('2027-11-01'))).toBe(365);
    expect(daysBetween(d('2028-02-01'), d('2028-03-01'))).toBe(29); // leap year
    expect(daysBetween(d('2026-11-10'), d('2026-11-01'))).toBe(0);
  });
});

describe('POST /loans', () => {
  test('creates a loan (201) with defaults: per month, on remaining principal', async () => {
    const { owner, borrower } = await setup();
    const res = await createLoan(owner, borrower.id);

    expect(res.status).toBe(201);
    const loan = res.body.data.loan;
    expect(loan).toMatchObject({
      status: 'active',
      borrower: { id: borrower.id, name: 'Rakesh Kumar' },
      principal: 50000,
      ratePercent: 2,
      ratePeriod: 'month',
      interestType: 'reducing',
      startDate: START,
      principalOutstanding: 50000,
      monthlyInterest: 1000,
    });
    expect(loan.loanNumber).toBe('Loan-1'); // P10: Loan-1, Loan-2 … per lender
    expect(loan.kind).toBe('byaj'); // a body without "kind" is a byaj loan (older app)
  });

  test('accepts decimals up to 2 places (₹10,000.50 @ 1.75%)', async () => {
    const { owner, borrower } = await setup();
    const res = await createLoan(owner, borrower.id, { principal: 10000.5, ratePercent: 1.75 });
    expect(res.status).toBe(201);
    expect(res.body.data.loan.principal).toBe(10000.5);
    expect(res.body.data.loan.ratePercent).toBe(1.75);
  });

  test('a loan dated today has no interest yet', async () => {
    const { owner, borrower } = await setup();
    const { todayInIndia } = require('../src/modules/loans/loan.validation');
    const res = await createLoan(owner, borrower.id, { startDate: todayInIndia() });
    expect(res.status).toBe(201);
    expect(res.body.data.loan.interestAccrued).toBe(0);
    expect(res.body.data.loan.totalOutstanding).toBe(50000);
  });

  test.each([
    ['principal 0', { principal: 0 }],
    ['negative principal', { principal: -5000 }],
    ['principal with 3 decimals', { principal: 100.123 }],
    ['principal as text', { principal: '50000' }],
    ['principal above ₹10 crore', { principal: 100000001 }],
    ['rate 0', { ratePercent: 0 }],
    ['rate above 100', { ratePercent: 101 }],
    ['unknown rate period', { ratePeriod: 'week' }],
    ['unknown interest type', { interestType: 'compound' }],
    ['future start date', { startDate: '2099-01-01' }],
    ['impossible date', { startDate: '2026-02-30' }],
    ['wrong date format', { startDate: '01-11-2026' }],
  ])('%s returns 400', async (_label, overrides) => {
    const { owner, borrower } = await setup();
    const res = await createLoan(owner, borrower.id, overrides);
    expect(res.status).toBe(400);
  });

  test('missing borrowerId returns 400', async () => {
    const { owner } = await setup();
    const res = await api()
      .post('/api/v1/loans')
      .set('Authorization', owner.auth)
      .send({ principal: 50000, ratePercent: 2, startDate: START });
    expect(res.status).toBe(400);
  });

  test("using another owner's borrower returns 404", async () => {
    const a = await setup();
    const b = await registerOwner();
    const res = await createLoan(b, a.borrower.id);
    expect(res.status).toBe(404);
  });

  test('unknown borrower returns 404', async () => {
    const { owner } = await setup();
    const res = await createLoan(owner, new mongoose.Types.ObjectId().toString());
    expect(res.status).toBe(404);
  });

  test('a forged ownerId in the body is ignored', async () => {
    const a = await setup();
    const b = await registerOwner();
    const res = await createLoan(a.owner, a.borrower.id, { ownerId: b.user.id });
    expect(res.status).toBe(201);
    expect((await getLoan(b, res.body.data.loan.id)).status).toBe(404);
    expect((await getLoan(a.owner, res.body.data.loan.id)).status).toBe(200);
  });

  test('without a token returns 401', async () => {
    const res = await api().post('/api/v1/loans').send({});
    expect(res.status).toBe(401);
  });
});

describe('GET /loans/:id (details with interest till a date)', () => {
  test('after 30 days: ₹1,000 interest, ₹51,000 total', async () => {
    const { owner, borrower } = await setup();
    const { body } = await createLoan(owner, borrower.id);
    const res = await getLoan(owner, body.data.loan.id, '2026-12-01');

    expect(res.status).toBe(200);
    expect(res.body.data.loan).toMatchObject({
      asOf: '2026-12-01',
      daysElapsed: 30,
      principalOutstanding: 50000,
      interestAccrued: 1000,
      totalOutstanding: 51000,
    });
  });

  test('after 1 year (365 days): ₹12,166.67 interest', async () => {
    const { owner, borrower } = await setup();
    const { body } = await createLoan(owner, borrower.id);
    const res = await getLoan(owner, body.data.loan.id, '2027-11-01');
    expect(res.body.data.loan.interestAccrued).toBe(12166.67);
    expect(res.body.data.loan.totalOutstanding).toBe(62166.67);
  });

  test('24% per year gives the same as 2% per month', async () => {
    const { owner, borrower } = await setup();
    const { body } = await createLoan(owner, borrower.id, { ratePercent: 24, ratePeriod: 'year' });
    const res = await getLoan(owner, body.data.loan.id, '2026-12-01');
    expect(res.body.data.loan.interestAccrued).toBe(1000);
    expect(res.body.data.loan.monthlyInterest).toBe(1000);
  });

  test('flat interest: same result until payments exist', async () => {
    const { owner, borrower } = await setup();
    const { body } = await createLoan(owner, borrower.id, { interestType: 'flat' });
    const res = await getLoan(owner, body.data.loan.id, '2026-12-01');
    expect(res.body.data.loan.interestType).toBe('flat');
    expect(res.body.data.loan.interestAccrued).toBe(1000);
  });

  test('without asOf uses today and returns a date', async () => {
    const { owner, borrower } = await setup();
    const { body } = await createLoan(owner, borrower.id);
    const res = await getLoan(owner, body.data.loan.id);
    expect(res.status).toBe(200);
    expect(res.body.data.loan.asOf).toMatch(/^\d{4}-\d{2}-\d{2}$/);
  });

  test('asOf before the start date returns 400', async () => {
    const { owner, borrower } = await setup();
    const { body } = await createLoan(owner, borrower.id);
    const res = await getLoan(owner, body.data.loan.id, '2026-10-01');
    expect(res.status).toBe(400);
  });

  test("owner B gets 404 for owner A's loan", async () => {
    const a = await setup();
    const b = await registerOwner();
    const { body } = await createLoan(a.owner, a.borrower.id);
    const res = await getLoan(b, body.data.loan.id);
    expect(res.status).toBe(404);
  });

  test('malformed loan id returns 400', async () => {
    const { owner } = await setup();
    const res = await api().get('/api/v1/loans/abc').set('Authorization', owner.auth);
    expect(res.status).toBe(400);
  });
});

describe('GET /loans and borrower loan summaries', () => {
  test('lists only my loans, newest first, with pagination', async () => {
    const a = await setup();
    const b = await setup();
    for (const p of [10000, 20000, 30000]) await createLoan(a.owner, a.borrower.id, { principal: p });
    await createLoan(b.owner, b.borrower.id, { principal: 99999 });

    const page1 = await api().get('/api/v1/loans?limit=2').set('Authorization', a.owner.auth);
    expect(page1.status).toBe(200);
    expect(page1.body.data.items.map((l) => l.principal)).toEqual([30000, 20000]);

    const page2 = await api()
      .get(`/api/v1/loans?limit=2&cursor=${page1.body.data.nextCursor}`)
      .set('Authorization', a.owner.auth);
    expect(page2.body.data.items.map((l) => l.principal)).toEqual([10000]);
    expect(page2.body.data.nextCursor).toBeNull();
  });

  test('filters by borrower and status', async () => {
    const { owner, borrower } = await setup();
    const other = await createBorrower(owner, { name: 'Sunita Devi' });
    await createLoan(owner, borrower.id, { principal: 50000 });
    await createLoan(owner, other.id, { principal: 25000 });

    const byBorrower = await api()
      .get(`/api/v1/loans?borrowerId=${other.id}`)
      .set('Authorization', owner.auth);
    expect(byBorrower.body.data.items.map((l) => l.principal)).toEqual([25000]);

    const closed = await api().get('/api/v1/loans?status=closed').set('Authorization', owner.auth);
    expect(closed.body.data.items).toEqual([]);
  });

  test('GET /borrowers/:id/loans lists that borrower\'s loans', async () => {
    const { owner, borrower } = await setup();
    await createLoan(owner, borrower.id, { principal: 50000 });
    await createLoan(owner, borrower.id, { principal: 20000 });

    const res = await api().get(`/api/v1/borrowers/${borrower.id}/loans`).set('Authorization', owner.auth);
    expect(res.status).toBe(200);
    expect(res.body.data.items).toHaveLength(2);
  });

  test("GET /borrowers/:id/loans for another owner's borrower returns 404", async () => {
    const a = await setup();
    const b = await registerOwner();
    const res = await api().get(`/api/v1/borrowers/${a.borrower.id}/loans`).set('Authorization', b.auth);
    expect(res.status).toBe(404);
  });

  test('borrower shows active loan count and total outstanding', async () => {
    const { owner, borrower } = await setup();
    const { todayInIndia } = require('../src/modules/loans/loan.validation');
    const today = todayInIndia();
    await createLoan(owner, borrower.id, { principal: 50000, startDate: today });
    await createLoan(owner, borrower.id, { principal: 20000, startDate: today });

    const res = await api().get(`/api/v1/borrowers/${borrower.id}`).set('Authorization', owner.auth);
    expect(res.body.data.borrower.loans).toEqual({ activeCount: 2, totalOutstanding: 70000 });
  });
});
