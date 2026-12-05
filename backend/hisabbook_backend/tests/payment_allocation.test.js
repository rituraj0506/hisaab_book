/**
 * Step 4 — where a payment goes (pure). Example numbers from the client PDF, section 7.
 */
const {
  buildSchedule,
  allocateSchedulePayment,
  applyToInstallments,
  allocateByajPayment,
  scheduleDuePaise,
} = require('../src/modules/loans/engine');

const rs = (r) => Math.round(r * 100);

/** Loan A kishte: 9,833.33 = interest 1,500 + principal 8,333.33. */
const loanA = () =>
  buildSchedule({
    kind: 'emi',
    principalPaise: rs(100000),
    givenOn: '2026-12-03',
    interest: { mode: 'rate', method: 'flat', rateBps: 1800, ratePer: 'loan' },
    emi: { count: 12, frequency: 'monthly' },
  }).installments;

describe('EMI payment split', () => {
  test('PDF example: ₹5,000, then ₹500 penalty, then ₹6,000 → ₹666.67 to kisht 2', () => {
    let kishte = loanA();

    const first = allocateSchedulePayment({ installments: kishte }, rs(5000));
    expect(first.kishte).toEqual([{ no: 1, penaltyPaise: 0, interestPaise: rs(1500), principalPaise: rs(3500) }]);
    kishte = applyToInstallments(kishte, first.kishte);

    kishte[0] = { ...kishte[0], penaltyPaise: rs(500) }; // added after the due date (step 5)

    const second = allocateSchedulePayment({ installments: kishte }, rs(6000));
    expect(second.kishte).toEqual([
      { no: 1, penaltyPaise: rs(500), interestPaise: 0, principalPaise: rs(4833.33) },
      { no: 2, penaltyPaise: 0, interestPaise: rs(666.67), principalPaise: 0 },
    ]);
    expect(second).toMatchObject({
      penaltyPaise: rs(500), interestPaise: rs(666.67), principalPaise: rs(4833.33), closesLoan: false,
    });
  });

  test('a charge still to collect is taken first (P13)', () => {
    const r = allocateSchedulePayment({ installments: loanA(), pendingChargesPaise: rs(2500) }, rs(3000));
    expect(r.chargesPaise).toBe(rs(2500));
    expect(r.kishte).toEqual([{ no: 1, penaltyPaise: 0, interestPaise: rs(500), principalPaise: 0 }]);
  });

  test('advance: three kishte at once clears 1, 2 and 3', () => {
    const r = allocateSchedulePayment({ installments: loanA() }, rs(9833.33 * 3));
    expect(r.kishte.map((k) => k.no)).toEqual([1, 2, 3]);
    expect(r.interestPaise + r.principalPaise).toBe(rs(29499.99));
  });

  test('exactly everything closes the loan', () => {
    const r = allocateSchedulePayment({ installments: loanA() }, rs(118000));
    expect(r.closesLoan).toBe(true);
    expect(r.kishte).toHaveLength(12);
    expect(r.principalPaise).toBe(rs(100000));
    expect(r.interestPaise).toBe(rs(18000));
  });

  test('more than is due is refused with the right amount', () => {
    expect(() => allocateSchedulePayment({ installments: loanA() }, rs(118000.01)))
      .toThrow('more than what is due (₹118000.00)');
  });

  test('paid kishte are skipped', () => {
    let kishte = loanA();
    kishte = applyToInstallments(kishte, allocateSchedulePayment({ installments: kishte }, rs(9833.33)).kishte);
    const r = allocateSchedulePayment({ installments: kishte }, rs(100));
    expect(r.kishte).toEqual([{ no: 2, penaltyPaise: 0, interestPaise: rs(100), principalPaise: 0 }]);
    expect(scheduleDuePaise({ installments: kishte })).toBe(rs(118000 - 9833.33));
  });

  test('waived penalty is not collected', () => {
    const kishte = loanA();
    kishte[0] = { ...kishte[0], penaltyPaise: rs(500), penaltyWaivedPaise: rs(500) };
    const r = allocateSchedulePayment({ installments: kishte }, rs(100));
    expect(r.penaltyPaise).toBe(0);
  });

  test('undo takes back exactly what was added', () => {
    const before = loanA();
    const alloc = allocateSchedulePayment({ installments: before }, rs(12345.67));
    const after = applyToInstallments(before, alloc.kishte);
    const undone = applyToInstallments(after, alloc.kishte, -1);
    const paid = (k) => [k.principalPaidPaise ?? 0, k.interestPaidPaise ?? 0, k.penaltyPaidPaise ?? 0];
    expect(undone.map(paid)).toEqual(before.map(() => [0, 0, 0]));
  });

  test('input kishte are never changed', () => {
    const kishte = loanA();
    const copy = JSON.parse(JSON.stringify(kishte));
    applyToInstallments(kishte, allocateSchedulePayment({ installments: kishte }, rs(500)).kishte);
    expect(kishte).toEqual(copy);
  });
});

describe('byaj counted through principal changes', () => {
  const { byajAccruedPaise, byajLate } = require('../src/modules/loans/engine');
  const terms = (history = [], flat = false) => ({
    startOn: '2026-12-03', principalPaise: rs(50000), rateBps: 200, ratePeriod: 'month', flat, history,
  });

  test('₹50,000 at 2%: ₹1,000 a month, ₹500 for 15 days', () => {
    expect(byajAccruedPaise(terms(), '2027-01-02')).toBe(rs(1000)); // 30 days
    expect(byajAccruedPaise(terms(), '2026-12-18')).toBe(rs(500));
    expect(byajAccruedPaise(terms(), '2026-12-03')).toBe(0);
  });

  test('₹20,000 returned after 30 days: next 30 days on ₹30,000 = ₹600', () => {
    const h = [{ on: '2027-01-02', outstandingPaise: rs(30000) }];
    expect(byajAccruedPaise(terms(h), '2027-02-01')).toBe(rs(1000 + 600));
  });

  test('flat byaj ignores principal returned', () => {
    const h = [{ on: '2027-01-02', outstandingPaise: rs(30000) }];
    expect(byajAccruedPaise(terms(h, true), '2027-02-01')).toBe(rs(2000));
  });

  test('part of a month\'s byaj paid: that month stays late', () => {
    // Due 3 Jan (₹1,000 by then, 31 days → ₹1,033.33); only ₹600 paid. Today 20 Jan.
    const late = byajLate(terms(), rs(600), '2027-01-20');
    expect(late.count).toBe(1);
    expect(late.oldestDueOn).toBe('2027-01-03');
    expect(late.amountPaise).toBe(byajAccruedPaise(terms(), '2027-01-03') - rs(600));
  });

  test('byaj paid up to the due date: nothing late; due today is not late', () => {
    const owedJan3 = byajAccruedPaise(terms(), '2027-01-03');
    expect(byajLate(terms(), owedJan3, '2027-01-20').count).toBe(0);
    expect(byajLate(terms(), 0, '2027-01-03').count).toBe(0);
    expect(byajLate(terms(), 0, '2027-01-04').count).toBe(1);
  });
});

describe('byaj payment split', () => {
  test('byaj first, the rest reduces principal', () => {
    const r = allocateByajPayment({ principalOutstandingPaise: rs(50000), interestDuePaise: rs(1000) }, rs(21000));
    expect(r).toMatchObject({ interestPaise: rs(1000), principalPaise: rs(20000), closesLoan: false });
  });

  test('less than the byaj: all goes to byaj', () => {
    const r = allocateByajPayment({ principalOutstandingPaise: rs(50000), interestDuePaise: rs(1000) }, rs(600));
    expect(r).toMatchObject({ interestPaise: rs(600), principalPaise: 0 });
  });

  test('charges, then penalty, then byaj, then principal; all of it closes', () => {
    const r = allocateByajPayment({
      principalOutstandingPaise: rs(50000), interestDuePaise: rs(1000), penaltyDuePaise: rs(100), pendingChargesPaise: rs(500),
    }, rs(51600));
    expect(r).toMatchObject({
      chargesPaise: rs(500), penaltyPaise: rs(100), interestPaise: rs(1000), principalPaise: rs(50000), closesLoan: true,
    });
  });

  test('more than is due is refused', () => {
    expect(() => allocateByajPayment({ principalOutstandingPaise: rs(100), interestDuePaise: 0 }, rs(101)))
      .toThrow('more than what is due');
  });
});
