/**
 * First EMI later than usual (client requirement, 16 Dec 2026).
 * Flat interest per week / month / year is charged from the loan date to the last EMI, so moving
 * the first EMI 10 days later made the EMI 1,347.22 instead of 1,333.33. With grace the interest
 * is for the usual schedule's days: the EMI stays exactly as with the usual first date, and the
 * due dates stay as chosen.
 */
const { buildSchedule } = require('../src/modules/loans/engine');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');

const rs = (rupees) => Math.round(rupees * 100);
const emiOf = (s) => s.installments[0].totalPaise;

const fivePerMonth = { mode: 'rate', method: 'flat', rateBps: 500, ratePer: 'month' };

/** The client's example: ₹10,000 at 5% a month, 12 monthly EMIs, given 16 Dec 2026. */
const client = (emi = {}, extra = {}) =>
  buildSchedule({
    kind: 'emi',
    principalPaise: rs(10000),
    givenOn: '2026-12-16',
    interest: fivePerMonth,
    emi: { count: 12, frequency: 'monthly', ...emi },
    ...extra,
  });

describe('engine: first EMI later than usual', () => {
  test('client example without grace: 1,347.22 (370 days of interest) — unchanged behaviour', () => {
    const s = client({ firstDueOn: '2027-01-26' });
    expect(emiOf(s)).toBe(rs(1347.22));
    expect(s.interestDays).toBe(370);
    expect(s.firstDueLateDays).toBe(10);
    expect(s.graceMatters).toBe(true);
    expect(s.graceDays).toBe(0);
  });

  test('client example with grace: 1,333.33, dates as chosen, 10 grace days', () => {
    const s = client({ firstDueOn: '2027-01-26', firstDueGrace: true });
    expect(emiOf(s)).toBe(rs(1333.33));
    expect(s.interestPaise).toBe(rs(6000));
    expect(s.interestDays).toBe(360);
    expect(s.graceDays).toBe(10);
    expect(s.firstDueOn).toBe('2027-01-26');
    expect(s.lastDueOn).toBe('2027-12-26');
    expect(s.installments.map((k) => k.totalPaise)).toEqual(client().installments.map((k) => k.totalPaise));
  });

  test('the usual first date typed by hand: not later, grace changes nothing', () => {
    const s = client({ firstDueOn: '2027-01-16', firstDueGrace: true });
    expect(s.firstDueLateDays).toBe(0);
    expect(s.graceMatters).toBe(false);
    expect(s.graceDays).toBe(0);
    expect(emiOf(s)).toBe(rs(1333.33));
  });

  test('first EMI earlier than usual: fewer days of interest as before, no grace', () => {
    const early = client({ firstDueOn: '2027-01-10', firstDueGrace: true });
    expect(early.firstDueLateDays).toBe(0);
    expect(early.graceDays).toBe(0);
    expect(early.interestDays).toBe(354);
  });

  test('18% on the loan amount (client example 2): 9,833.33 either way, choice not offered', () => {
    for (const grace of [true, false]) {
      const s = buildSchedule({
        kind: 'emi',
        principalPaise: rs(100000),
        givenOn: '2026-12-16',
        interest: { mode: 'rate', method: 'flat', rateBps: 1800, ratePer: 'loan' },
        emi: { count: 12, frequency: 'monthly', firstDueOn: '2027-01-30', firstDueGrace: grace },
      });
      expect(emiOf(s)).toBe(rs(9833.33));
      expect(s.graceMatters).toBe(false);
      expect(s.graceDays).toBe(0);
    }
  });

  test('fixed interest amount and no interest: choice not offered', () => {
    for (const interest of [{ mode: 'amount', method: 'flat', amountPaise: rs(2000) }, { mode: 'none' }]) {
      const s = client({ firstDueOn: '2027-01-26', firstDueGrace: true }, { interest });
      expect(s.graceMatters).toBe(false);
      expect(s.graceDays).toBe(0);
    }
  });

  test('reducing interest does not depend on dates: choice not offered', () => {
    const interest = { mode: 'rate', method: 'reducing', rateBps: 200, ratePer: 'month' };
    const late = client({ firstDueOn: '2027-01-26' }, { interest });
    const usual = client({}, { interest });
    expect(late.graceMatters).toBe(false);
    expect(late.installments.map((k) => k.totalPaise)).toEqual(usual.installments.map((k) => k.totalPaise));
  });

  test.each([
    ['monthly, 24% a year', { mode: 'rate', method: 'flat', rateBps: 2400, ratePer: 'year' },
      { count: 12, frequency: 'monthly' }, '2027-01-30'],
    ['monthly, 2% a week', { mode: 'rate', method: 'flat', rateBps: 200, ratePer: 'week' },
      { count: 6, frequency: 'monthly' }, '2027-01-21'],
    ['weekly, 2% a week', { mode: 'rate', method: 'flat', rateBps: 200, ratePer: 'week' },
      { count: 10, frequency: 'weekly' }, '2026-12-28'],
    ['daily Mon–Sat, 3% a month', { mode: 'rate', method: 'flat', rateBps: 300, ratePer: 'month' },
      { count: 60, frequency: 'daily', weekdays: [1, 2, 3, 4, 5, 6] }, '2026-12-24'],
  ])('%s: with grace every EMI equals the usual schedule', (_, interest, emi, firstDueOn) => {
    const base = { kind: 'emi', principalPaise: rs(50000), givenOn: '2026-12-16', interest };
    const usual = buildSchedule({ ...base, emi });
    const grace = buildSchedule({ ...base, emi: { ...emi, firstDueOn, firstDueGrace: true } });
    const extra = buildSchedule({ ...base, emi: { ...emi, firstDueOn } });

    expect(grace.graceDays).toBeGreaterThan(0);
    expect(grace.installments.map((k) => k.totalPaise)).toEqual(usual.installments.map((k) => k.totalPaise));
    expect(grace.interestPaise).toBe(usual.interestPaise);
    expect(grace.installments[0].dueOn).toBe(firstDueOn);
    expect(extra.interestPaise).toBeGreaterThan(usual.interestPaise);
  });

  test('upfront interest with grace: the same upfront interest as the usual schedule', () => {
    const usual = client({}, { upfrontInterest: true });
    const grace = client({ firstDueOn: '2027-01-26', firstDueGrace: true }, { upfrontInterest: true });
    expect(grace.upfrontInterestPaise).toBe(usual.upfrontInterestPaise);
    expect(grace.upfrontInterestPaise).toBe(rs(6000));
  });
});

// ---------------------------------------------------------------------------
describe('API: first EMI later than usual', () => {
  beforeAll(startDb);
  afterAll(stopDb);
  beforeEach(clearDb);

  const body = (borrowerId, emi = {}) => ({
    kind: 'emi',
    borrowerId,
    principal: 10000,
    givenOn: '2026-12-16',
    interest: { mode: 'rate', method: 'flat', ratePercent: 5, ratePer: 'month' },
    emi: { count: 12, frequency: 'monthly', ...emi },
  });

  async function setup() {
    const owner = await registerOwner();
    const borrower = await createBorrower(owner, { name: 'Sandeep' });
    return { owner, borrower };
  }
  const post = (owner, path, data) =>
    api().post(`/api/v1/loans${path}`).set('Authorization', owner.auth).send(data);

  test('preview shows both choices with their EMI', async () => {
    const { owner, borrower } = await setup();
    const res = await post(owner, '/preview', body(borrower.id, { firstDueOn: '2027-01-26', firstDueGrace: true }));
    expect(res.status).toBe(200);
    const { loan } = res.body.data;
    expect(loan.installmentAmount).toBe(1333.33);
    expect(loan.firstDueGraceDays).toBe(10);
    expect(loan.firstDueChoice).toEqual({
      lateDays: 10,
      grace: true,
      withGrace: expect.objectContaining({ installmentAmount: 1333.33, interestTotal: 6000 }),
      withoutGrace: expect.objectContaining({ installmentAmount: 1347.22, interestTotal: 6166.67 }),
    });
  });

  test('preview with the usual first date: no choice', async () => {
    const { owner, borrower } = await setup();
    const res = await post(owner, '/preview', body(borrower.id));
    expect(res.body.data.loan.firstDueChoice).toBeUndefined();
    expect(res.body.data.loan.firstDueGraceDays).toBe(0);
  });

  test('create with grace saves 10 grace days and EMI 1,333.33; the loan page shows them', async () => {
    const { owner, borrower } = await setup();
    const res = await post(owner, '', body(borrower.id, { firstDueOn: '2027-01-26', firstDueGrace: true }));
    expect(res.status).toBe(201);
    const { loan } = res.body.data;
    expect(loan.installmentAmount).toBe(1333.33);
    expect(loan.firstDueGraceDays).toBe(10);
    expect(loan.firstDueOn).toBe('2027-01-26');

    const got = await api().get(`/api/v1/loans/${loan.id}`).set('Authorization', owner.auth);
    expect(got.body.data.loan.firstDueGraceDays).toBe(10);
    expect(got.body.data.loan.installmentAmount).toBe(1333.33);
  });

  test('an older app (no firstDueGrace) keeps the old result: 1,347.22, no grace', async () => {
    const { owner, borrower } = await setup();
    const res = await post(owner, '', body(borrower.id, { firstDueOn: '2027-01-26' }));
    expect(res.status).toBe(201);
    expect(res.body.data.loan.installmentAmount).toBe(1347.22);
    expect(res.body.data.loan.firstDueGraceDays).toBe(0);
  });

  test('firstDueGrace must be true or false', async () => {
    const { owner, borrower } = await setup();
    const res = await post(owner, '/preview', body(borrower.id, { firstDueOn: '2027-01-26', firstDueGrace: 'yes' }));
    expect(res.status).toBe(400);
  });
});
