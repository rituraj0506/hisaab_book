/**
 * Step 5 — penalty: automatic (once per late kisht / byaj month, grace days, P6 back-dated
 * payment), paid first, undo, and the lender's add / waive. Dates relative to today.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const {
  addDays,
  dueDates,
  kishtAutoPenaltyPaise,
  byajLateMonths,
  byajAccruedPaise,
} = require('../src/modules/loans/engine');

const rs = (r) => Math.round(r * 100);

// ---------------------------------------------------------------------------
describe('engine: automatic penalty', () => {
  const kisht = (extra = {}) => ({ dueOn: '2027-01-03', clearedOn: null, rulePaise: rs(500), graceDays: 0, ...extra });

  test('not on the due date, from the next day, once', () => {
    expect(kishtAutoPenaltyPaise(kisht(), '2027-01-03')).toBe(0);
    expect(kishtAutoPenaltyPaise(kisht(), '2027-01-04')).toBe(rs(500));
    expect(kishtAutoPenaltyPaise(kisht(), '2027-06-30')).toBe(rs(500)); // never grows per day
  });

  test('grace days: added only after the last grace day', () => {
    expect(kishtAutoPenaltyPaise(kisht({ graceDays: 3 }), '2027-01-06')).toBe(0);
    expect(kishtAutoPenaltyPaise(kisht({ graceDays: 3 }), '2027-01-07')).toBe(rs(500));
  });

  test('paid in time (even on the last grace day): none; paid late: it stays', () => {
    expect(kishtAutoPenaltyPaise(kisht({ clearedOn: '2027-01-03' }), '2027-02-01')).toBe(0);
    expect(kishtAutoPenaltyPaise(kisht({ graceDays: 3, clearedOn: '2027-01-06' }), '2027-02-01')).toBe(0);
    expect(kishtAutoPenaltyPaise(kisht({ clearedOn: '2027-01-04' }), '2027-02-01')).toBe(rs(500));
  });

  test('rule ₹0: never', () => {
    expect(kishtAutoPenaltyPaise(kisht({ rulePaise: 0 }), '2027-06-30')).toBe(0);
  });

  describe('byaj months', () => {
    const terms = { startOn: '2026-12-03', principalPaise: rs(50000), rateBps: 200, ratePeriod: 'month', flat: false, history: [] };
    const owedJan3 = byajAccruedPaise(terms, '2027-01-03');

    test('a month not paid by its date is late from the next day', () => {
      expect(byajLateMonths(terms, [], 0, '2027-01-03')).toBe(0);
      expect(byajLateMonths(terms, [], 0, '2027-01-04')).toBe(1);
      expect(byajLateMonths(terms, [], 0, '2027-02-10')).toBe(2);
    });

    test('paid by the date: not late; part paid or paid late: late', () => {
      expect(byajLateMonths(terms, [{ on: '2027-01-02', totalPaise: owedJan3 }], 0, '2027-01-20')).toBe(0);
      expect(byajLateMonths(terms, [{ on: '2027-01-02', totalPaise: owedJan3 - 1 }], 0, '2027-01-20')).toBe(1);
      expect(byajLateMonths(terms, [{ on: '2027-01-05', totalPaise: owedJan3 }], 0, '2027-01-20')).toBe(1);
      expect(byajLateMonths(terms, [{ on: '2027-01-05', totalPaise: owedJan3 }], 3, '2027-01-20')).toBe(0);
    });
  });
});

// ---------------------------------------------------------------------------
describe('API', () => {
  beforeAll(startDb);
  afterAll(stopDb);
  beforeEach(clearDb);

  const TODAY = todayInIndia();
  const GIVEN = addDays(TODAY, -70); // kishte 1 and 2 are late
  const DUES = dueDates({ frequency: 'monthly', count: 12, givenOn: GIVEN });

  async function setup() {
    const owner = await registerOwner();
    const borrower = await createBorrower(owner, { name: 'Sandeep' });
    return { owner, borrower };
  }
  const createLoan = async (owner, body) => {
    const res = await api().post('/api/v1/loans').set('Authorization', owner.auth).send(body);
    if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
    return res.body.data.loan;
  };
  const loanA = (borrowerId, penalty = { amount: 500, graceDays: 0 }, extra = {}) => ({
    kind: 'emi',
    borrowerId,
    principal: 100000,
    givenOn: GIVEN,
    interest: { mode: 'rate', ratePercent: 18, ratePer: 'loan' },
    emi: { count: 12, frequency: 'monthly' },
    penalty,
    ...extra,
  });
  const getLoan = async (owner, id) =>
    (await api().get(`/api/v1/loans/${id}`).set('Authorization', owner.auth)).body.data.loan;
  const pay = (owner, id, body) =>
    api().post(`/api/v1/loans/${id}/payments`).set('Authorization', owner.auth).send({ mode: 'cash', ...body });
  const penalty = (owner, id, body) =>
    api().post(`/api/v1/loans/${id}/penalties`).set('Authorization', owner.auth).send({ reason: 'As agreed', ...body });

  test('each late kisht gets ₹500 once; later kishte none', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const l = await getLoan(owner, loan.id);
    expect(l.installments.slice(0, 3).map((k) => k.penalty)).toEqual([500, 500, 0]);
    // Penalty is apart from the kisht (owner, 6 Dec 2026): due = kisht only.
    expect(l.installments[0]).toMatchObject({ penaltyAuto: 500, penaltyAdded: 0, penaltyLeft: 500, due: 9833.33, status: 'overdue' });
    expect(l.totalOutstanding).toBe(119000);
    expect(l).toMatchObject({ kishteLeft: 118000, penaltyLeft: 1000, penaltyTotal: 1000, penaltyPaid: 0 });
    expect(l.overdueAmount).toBe(19666.66); // late kishte, without penalty
  });

  test('grace days: no penalty while still inside them', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id, { amount: 500, graceDays: 50 }));
    const l = await getLoan(owner, loan.id);
    const graceOver = (d) => addDays(d, 50) < TODAY;
    expect(l.installments.slice(0, 2).map((k) => k.penalty)).toEqual(DUES.slice(0, 2).map((d) => (graceOver(d) ? 500 : 0)));
  });

  test('a long-late kisht still has only one penalty', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id, undefined, { givenOn: addDays(TODAY, -200) }));
    const l = await getLoan(owner, loan.id);
    const late = l.installments.filter((k) => k.status === 'overdue');
    expect(late.length).toBeGreaterThanOrEqual(6);
    expect(late.every((k) => k.penalty === 500)).toBe(true);
  });

  test('rule ₹0: nothing automatic', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id, { amount: 0 }));
    expect((await getLoan(owner, loan.id)).totalOutstanding).toBe(118000);
  });

  test('a kisht payment never touches the penalty (owner, 6 Dec 2026)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await pay(owner, loan.id, { amount: 5000 });
    expect(res.body.data.payment).toMatchObject({ purpose: 'kisht' });
    expect(res.body.data.payment.allocation.kishte[0]).toEqual({ no: 1, penalty: 0, interest: 1500, principal: 3500 });
    expect(res.body.data.loan.penaltyLeft).toBe(1000);
  });

  test('penalty is paid on its own, in parts: ₹500 of ₹1,000 leaves ₹500 (oldest kisht first)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await pay(owner, loan.id, { amount: 500, purpose: 'penalty' });
    expect(res.status).toBe(201);
    expect(res.body.data.payment).toMatchObject({ purpose: 'penalty', amount: 500 });
    expect(res.body.data.payment.allocation).toMatchObject({ penalty: 500, interest: 0, principal: 0, charges: 0 });
    expect(res.body.data.payment.allocation.kishte).toEqual([{ no: 1, penalty: 500, interest: 0, principal: 0 }]);
    const l = res.body.data.loan;
    expect(l).toMatchObject({ penaltyLeft: 500, penaltyPaid: 500, kishteLeft: 118000 });
    expect(l.installments[0]).toMatchObject({ penaltyPaid: 500, penaltyLeft: 0, due: 9833.33, status: 'overdue' });

    const tooMuch = await pay(owner, loan.id, { amount: 500.01, purpose: 'penalty' });
    expect(tooMuch.status).toBe(400);
    expect(tooMuch.body.message).toBe('Penalty left is ₹500.00. Enter ₹500.00 or less.');
  });

  test('penalty preview shows only penalty; no penalty → refused; bad purpose → 400', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const p = await api().post(`/api/v1/loans/${loan.id}/payments/preview`).set('Authorization', owner.auth)
      .send({ amount: 300, purpose: 'penalty' });
    expect(p.body.data.preview).toMatchObject({ purpose: 'penalty', dueBefore: 1000 });
    expect(p.body.data.preview.allocation).toMatchObject({ penalty: 300, interest: 0, principal: 0 });

    const none = await createLoan(owner, loanA(borrower.id, { amount: 0 }));
    const r = await pay(owner, none.id, { amount: 1, purpose: 'penalty' });
    expect(r.status).toBe(400);
    expect(r.body.message).toBe('There is no penalty to pay on this loan.');
    expect((await pay(owner, loan.id, { amount: 1, purpose: 'interest' })).status).toBe(400);
  });

  test('undo a penalty payment: the penalty is back', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await pay(owner, loan.id, { amount: 700, purpose: 'penalty' });
    const undo = await api()
      .post(`/api/v1/loans/${loan.id}/payments/${res.body.data.payment.id}/undo`)
      .set('Authorization', owner.auth)
      .send({ reason: 'Wrong loan' });
    expect(undo.status).toBe(200);
    expect(undo.body.data.loan).toMatchObject({ penaltyLeft: 1000, penaltyPaid: 0 });
  });

  test('paid late in full: kisht paid and not late any more; its penalty stays to collect', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const l = (await pay(owner, loan.id, { amount: 9833.33 })).body.data.loan;
    expect(l.installments[0]).toMatchObject({ status: 'paid', penalty: 500, penaltyPaid: 0, penaltyLeft: 500, due: 0 });
    expect(l.overdueCount).toBe(1); // only kisht 2
    expect(l.penaltyLeft).toBe(1000);
  });

  test('P6: back-dated payment on the due date removes that penalty; undo brings it back', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await pay(owner, loan.id, { amount: 9833.33, date: DUES[0] });
    const l = res.body.data.loan;
    expect(l.installments[0]).toMatchObject({ status: 'paid', penalty: 0 });
    expect(l.installments[1].penalty).toBe(500);
    expect(l.totalOutstanding).toBe(118000 - 9833.33 + 500);

    await api()
      .post(`/api/v1/loans/${loan.id}/payments/${res.body.data.payment.id}/undo`)
      .set('Authorization', owner.auth)
      .send({ reason: 'Wrong date' });
    const back = await getLoan(owner, loan.id);
    expect(back.installments[0]).toMatchObject({ status: 'overdue', penalty: 500 });
    expect(back.totalOutstanding).toBe(119000);
  });

  test('lender adds penalty to a kisht; it shows in history', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const res = await penalty(owner, loan.id, { action: 'add', amount: 200, kishtNo: 1, reason: 'Second reminder visit' });
    expect(res.status).toBe(200);
    expect(res.body.message).toBe('Penalty added');
    expect(res.body.data.loan.installments[0]).toMatchObject({ penalty: 700, penaltyAuto: 500, penaltyAdded: 200 });

    const items = (await api().get(`/api/v1/loans/${loan.id}/transactions`).set('Authorization', owner.auth)).body.data.items;
    expect(items[0]).toMatchObject({ type: 'penalty_added', amount: 200, kishtNo: 1, reason: 'Second reminder visit', allocation: null, canUndo: false });
  });

  test('waive part or all; never more than is left', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    let r = await penalty(owner, loan.id, { action: 'waive', amount: 300, kishtNo: 1 });
    expect(r.body.data.loan.installments[0]).toMatchObject({ penalty: 500, penaltyWaived: 300, penaltyLeft: 200, due: 9833.33 });

    r = await penalty(owner, loan.id, { action: 'waive', amount: 200.01, kishtNo: 1 });
    expect(r.status).toBe(400);
    expect(r.body.message).toBe('Only ₹200.00 penalty is left to waive.');

    r = await penalty(owner, loan.id, { action: 'waive', amount: 200, kishtNo: 1 });
    expect(r.body.data.loan.installments[0].penaltyLeft).toBe(0);

    r = await penalty(owner, loan.id, { action: 'waive', amount: 1, kishtNo: 3 });
    expect(r.body.message).toBe('There is no penalty to waive.');
  });

  test.each([
    ['no reason', { action: 'add', amount: 10, kishtNo: 1, reason: '' }, 400],
    ['bad action', { action: 'double', amount: 10, kishtNo: 1 }, 400],
    ['zero amount', { action: 'add', amount: 0, kishtNo: 1 }, 400],
    ['no kisht on an EMI loan', { action: 'add', amount: 10 }, 400],
    ['kisht that does not exist', { action: 'add', amount: 10, kishtNo: 99 }, 404],
  ])('%s → %i', async (_n, body, status) => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    expect((await penalty(owner, loan.id, body)).status).toBe(status);
  });

  test('closed loan: no penalty changes; other lender: 404', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id, { amount: 0 }));
    const other = await registerOwner();
    expect((await penalty(other, loan.id, { action: 'add', amount: 1, kishtNo: 1 })).status).toBe(404);
    await pay(owner, loan.id, { amount: 118000 });
    const r = await penalty(owner, loan.id, { action: 'add', amount: 1, kishtNo: 1 });
    expect(r.status).toBe(409);
    expect(r.body.code).toBe('LOAN_CLOSED');
  });

  test('all kishte paid, penalty left: loan stays open and not late; paying the penalty closes it (Q2)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const open = (await pay(owner, loan.id, { amount: 118000 })).body.data.loan;
    expect(open).toMatchObject({ status: 'active', kishteLeft: 0, penaltyLeft: 1000, totalOutstanding: 1000, overdueCount: 0, daysOverdue: 0 });
    const more = await pay(owner, loan.id, { amount: 1 });
    expect(more.status).toBe(400);
    expect(more.body.message).toContain('Penalty is paid separately');
    const l = (await pay(owner, loan.id, { amount: 1000, purpose: 'penalty' })).body.data.loan;
    expect(l).toMatchObject({ status: 'closed', totalOutstanding: 0 });
  });

  test('only penalty left: waiving the rest closes the loan', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    await pay(owner, loan.id, { amount: 118000 });
    await pay(owner, loan.id, { amount: 600, purpose: 'penalty' }); // kisht 1: 500, kisht 2: 100
    const r = await penalty(owner, loan.id, { action: 'waive', amount: 400, kishtNo: 2 });
    expect(r.body.data.loan).toMatchObject({ status: 'closed', totalOutstanding: 0, penaltyWaived: 400 });
  });

  test('settling early still takes the penalty (shown on its own line)', async () => {
    const { owner, borrower } = await setup();
    const loan = await createLoan(owner, loanA(borrower.id));
    const q = (await api().get(`/api/v1/loans/${loan.id}/settlement`).set('Authorization', owner.auth)).body.data.settlement;
    expect(q).toMatchObject({ penalty: 1000, total: 119000 });
    const s2 = await api().post(`/api/v1/loans/${loan.id}/settle`).set('Authorization', owner.auth).send({ mode: 'cash' });
    expect(s2.body.data.payment).toMatchObject({ purpose: 'settle', amount: 119000 });
    expect(s2.body.data.payment.allocation.penalty).toBe(1000);
    expect(s2.body.data.loan.status).toBe('closed');
  });

  describe('byaj loans', () => {
    const byaj = (borrowerId) => ({
      kind: 'byaj', borrowerId, principal: 50000, givenOn: GIVEN, interest: { ratePercent: 2 },
      penalty: { amount: 100, graceDays: 0 },
    });

    test('₹100 for each late month, in the totals; paid only as penalty', async () => {
      const { owner, borrower } = await setup();
      const loan = await createLoan(owner, byaj(borrower.id));
      const l = await getLoan(owner, loan.id);
      expect(l.byajPenalty).toMatchObject({ lateMonths: 2, total: 200, due: 200 });
      const owed = byajAccruedPaise({
        startOn: GIVEN, principalPaise: rs(50000), rateBps: 200, ratePeriod: 'month', flat: false, history: [],
      }, TODAY) / 100;
      expect(l.totalOutstanding).toBeCloseTo(50000 + owed + 200, 2);

      expect(l).toMatchObject({ penaltyLeft: 200 });
      expect(l.overdueAmount).toBeLessThan(l.totalOutstanding - 50000); // late byaj, no penalty inside

      const p = await pay(owner, loan.id, { amount: 250 });
      expect(p.body.data.payment.allocation).toMatchObject({ penalty: 0, interest: 250, principal: 0 });
      expect(p.body.data.loan.byajPenalty).toMatchObject({ paid: 0, due: 200 });
      const q = await pay(owner, loan.id, { amount: 200, purpose: 'penalty' });
      expect(q.body.data.payment.allocation).toMatchObject({ penalty: 200, interest: 0, principal: 0 });
      expect(q.body.data.loan.byajPenalty).toMatchObject({ paid: 200, due: 0 });
    });

    test('add and waive on a byaj loan', async () => {
      const { owner, borrower } = await setup();
      const loan = await createLoan(owner, byaj(borrower.id));
      await penalty(owner, loan.id, { action: 'add', amount: 50 });
      const r = await penalty(owner, loan.id, { action: 'waive', amount: 250 });
      expect(r.body.data.loan.byajPenalty).toMatchObject({ total: 250, waived: 250, due: 0 });
      expect((await penalty(owner, loan.id, { action: 'waive', amount: 1 })).status).toBe(400);
    });
  });
});
