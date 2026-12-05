/**
 * Step 1 — loan maths engine. Pure functions, no database.
 * Hand-worked examples come from the tracker (section 3) and the client PDF
 * (docs/client/Loan_Hisaab_Samjhein.pdf); if one of these fails, the documents and the
 * app disagree.
 */
const {
  percentOfPaise,
  addMonths,
  addDays,
  daysBetween,
  weekday,
  monthsAndDays,
  isValidDate,
  dueDates,
  interestDays,
  splitFlat,
  buildSchedule,
  computePayout,
  byajInterestPaise,
  byajDueDates,
} = require('../src/modules/loans/engine');

const rs = (rupees) => Math.round(rupees * 100); // ₹ → paise

const flat18OnLoan = { mode: 'rate', method: 'flat', rateBps: 1800, ratePer: 'loan' };
const monthly12 = { count: 12, frequency: 'monthly' };

function loanA(extra = {}) {
  return buildSchedule({
    kind: 'emi',
    principalPaise: rs(100000),
    givenOn: '2026-12-03',
    interest: flat18OnLoan,
    emi: monthly12,
    ...extra,
  });
}

/** Every schedule must add up exactly. */
function expectExact(s) {
  const sum = (key) => s.installments.reduce((t, r) => t + r[key], 0);
  expect(sum('principalPaise')).toBe(s.principalPaise);
  expect(sum('totalPaise')).toBe(s.installmentsTotalPaise);
  for (const r of s.installments) {
    expect(r.principalPaise).toBeGreaterThanOrEqual(0);
    expect(r.interestPaise).toBeGreaterThanOrEqual(0);
    expect(r.totalPaise).toBe(r.principalPaise + r.interestPaise);
    expect(r.totalPaise).toBeGreaterThan(0);
  }
  const interestInKishte = sum('interestPaise');
  expect(interestInKishte + s.upfrontInterestPaise).toBe(s.interestPaise);
}

// ---------------------------------------------------------------------------
describe('money and dates', () => {
  test('percent rounds half-up to the paisa', () => {
    expect(percentOfPaise(rs(100000), 250)).toBe(rs(2500)); // 2.5% of ₹1,00,000
    expect(percentOfPaise(rs(33333), 250)).toBe(rs(833.33)); // 833.325 → 833.33
    expect(percentOfPaise(rs(100000), 59)).toBe(rs(590)); // FreeBird penalty helper 0.59%
    expect(percentOfPaise(rs(100000), 0)).toBe(0);
  });

  test('valid and invalid dates', () => {
    expect(isValidDate('2028-02-29')).toBe(true);
    expect(isValidDate('2027-02-29')).toBe(false);
    expect(isValidDate('2026-13-01')).toBe(false);
    expect(isValidDate('3-12-2026')).toBe(false);
    expect(isValidDate(undefined)).toBe(false);
  });

  test('days between and weekday', () => {
    expect(daysBetween('2026-12-03', '2027-03-03')).toBe(90);
    expect(daysBetween('2026-12-03', '2027-12-03')).toBe(365);
    expect(daysBetween('2027-01-05', '2027-01-01')).toBe(-4);
    expect(weekday('2026-12-03')).toBe(4); // Thursday, as in the video
    expect(addDays('2026-12-31', 1)).toBe('2027-01-01');
  });

  test('month end: 31st becomes the last day of a short month', () => {
    expect(addMonths('2027-01-31', 1)).toBe('2027-02-28');
    expect(addMonths('2028-01-31', 1)).toBe('2028-02-29'); // leap year
    expect(addMonths('2027-01-31', 2, 31)).toBe('2027-03-31'); // anchor keeps the 31st
    expect(addMonths('2027-01-31', 3, 31)).toBe('2027-04-30');
    expect(addMonths('2026-12-03', 1)).toBe('2027-01-03'); // over a year end
    expect(addMonths('2026-12-03', 12)).toBe('2027-12-03');
  });

  test('closes-in text: 12 monthly kishte is 12 months, not "10 months 29 days"', () => {
    expect(monthsAndDays('2026-12-03', '2027-12-03')).toEqual({ months: 12, days: 0 });
    expect(monthsAndDays('2027-01-31', '2027-02-28')).toEqual({ months: 1, days: 0 });
    expect(monthsAndDays('2027-01-01', '2027-03-02')).toEqual({ months: 2, days: 1 });
    expect(monthsAndDays('2026-12-03', '2026-12-20')).toEqual({ months: 0, days: 17 });
  });
});

// ---------------------------------------------------------------------------
describe('kisht dates', () => {
  test('monthly: first kisht one month after the loan date', () => {
    const d = dueDates({ frequency: 'monthly', count: 12, givenOn: '2026-12-03' });
    expect(d[0]).toBe('2027-01-03');
    expect(d[11]).toBe('2027-12-03');
  });

  test('monthly from the 31st never skips a month', () => {
    const d = dueDates({ frequency: 'monthly', count: 4, givenOn: '2026-12-31' });
    expect(d).toEqual(['2027-01-31', '2027-02-28', '2027-03-31', '2027-04-30']);
  });

  test('monthly in a leap year uses 29 Feb', () => {
    const d = dueDates({ frequency: 'monthly', count: 2, givenOn: '2027-12-31' });
    expect(d).toEqual(['2028-01-31', '2028-02-29']);
  });

  test('weekly: every 7 days', () => {
    const d = dueDates({ frequency: 'weekly', count: 3, givenOn: '2026-12-03' });
    expect(d).toEqual(['2026-12-10', '2026-12-17', '2026-12-24']);
  });

  test('daily: starts next day (as in the video: given 3 Dec, first 4 Dec)', () => {
    const d = dueDates({ frequency: 'daily', count: 3, givenOn: '2026-12-03' });
    expect(d).toEqual(['2026-12-04', '2026-12-05', '2026-12-06']);
  });

  test('daily skipping Sunday', () => {
    const monToSat = [1, 2, 3, 4, 5, 6];
    const d = dueDates({ frequency: 'daily', count: 4, givenOn: '2026-12-03', weekdays: monToSat });
    expect(d).toEqual(['2026-12-04', '2026-12-05', '2026-12-07', '2026-12-08']); // 6 Dec is Sunday
  });

  test('daily with only one collection day works like weekly', () => {
    const d = dueDates({ frequency: 'daily', count: 2, givenOn: '2026-12-03', weekdays: [1] });
    expect(d).toEqual(['2026-12-07', '2026-12-14']);
  });

  test('custom first kisht date is respected', () => {
    const d = dueDates({
      frequency: 'monthly', count: 2, givenOn: '2026-12-03', firstDueOn: '2027-01-10',
    });
    expect(d).toEqual(['2027-01-10', '2027-02-10']);
  });

  test.each([
    [{ frequency: 'monthly', count: 1, givenOn: '2026-12-03', firstDueOn: '2026-12-03' }, 'after the loan date'],
    [{ frequency: 'monthly', count: 1, givenOn: '2026-12-03', firstDueOn: '2026-12-01' }, 'after the loan date'],
    [{ frequency: 'daily', count: 2, givenOn: '2026-12-03', weekdays: [] }, 'at least one'],
    [{ frequency: 'daily', count: 2, givenOn: '2026-12-03', weekdays: [7] }, '0 (Sunday)'],
    [{ frequency: 'daily', count: 2, givenOn: '2026-12-03', weekdays: [1], firstDueOn: '2026-12-06' }, 'not one of the chosen'],
    [{ frequency: 'yearly', count: 2, givenOn: '2026-12-03' }, 'daily, weekly or monthly'],
    [{ frequency: 'monthly', count: 0, givenOn: '2026-12-03' }, 'at least 1'],
    [{ frequency: 'monthly', count: 1.5, givenOn: '2026-12-03' }, 'at least 1'],
    [{ frequency: 'daily', count: 366, givenOn: '2026-12-03' }, 'At most 365'],
    [{ frequency: 'weekly', count: 521, givenOn: '2026-12-03' }, 'At most 520'],
    [{ frequency: 'monthly', count: 241, givenOn: '2026-12-03' }, 'At most 240'],
    [{ frequency: 'monthly', count: 1, givenOn: '2026-12-03', firstDueOn: '2027-02-30' }, 'not a valid date'],
  ])('rejected: %o', (input, message) => {
    expect(() => dueDates(input)).toThrow(message);
  });

  test('upper limits are allowed', () => {
    expect(dueDates({ frequency: 'daily', count: 365, givenOn: '2026-12-03' })).toHaveLength(365);
    expect(dueDates({ frequency: 'weekly', count: 520, givenOn: '2026-12-03' })).toHaveLength(520);
  });
});

// ---------------------------------------------------------------------------
describe('EMI flat — examples from the client PDF', () => {
  test('A: ₹1,00,000, 18% on the loan, 12 monthly → EMI 9,833.33, last 9,833.37', () => {
    const s = loanA();
    expect(s.interestPaise).toBe(rs(18000));
    expect(s.installmentsTotalPaise).toBe(rs(118000));
    expect(s.installments).toHaveLength(12);
    for (const r of s.installments.slice(0, 11)) {
      expect(r).toMatchObject({ totalPaise: rs(9833.33), principalPaise: rs(8333.33), interestPaise: rs(1500) });
    }
    expect(s.installments[11]).toMatchObject({
      no: 12, dueOn: '2027-12-03', totalPaise: rs(9833.37), principalPaise: rs(8333.37), interestPaise: rs(1500),
    });
    expect(s.firstDueOn).toBe('2027-01-03');
    expect(s.closesIn).toEqual({ months: 12, days: 0 });
    expectExact(s);
  });

  test('B: 2% per month flat for 12 months = exactly 24% (₹24,000), EMI 10,333.33', () => {
    const s = loanA({ interest: { mode: 'rate', method: 'flat', rateBps: 200, ratePer: 'month' } });
    expect(s.interestDays).toBe(360);
    expect(s.interestPaise).toBe(rs(24000));
    expect(s.installments[0].totalPaise).toBe(rs(10333.33));
    expect(s.installments[11].totalPaise).toBe(rs(10333.37));
    expectExact(s);
  });

  test('"18% per month" is ₹18,000 every month (₹2,16,000), not 18% once', () => {
    const s = loanA({ interest: { mode: 'rate', method: 'flat', rateBps: 1800, ratePer: 'month' } });
    expect(s.interestPaise).toBe(rs(216000));
    expectExact(s);
  });

  test('24% per year for 12 months equals 2% per month', () => {
    const s = loanA({ interest: { mode: 'rate', method: 'flat', rateBps: 2400, ratePer: 'year' } });
    expect(s.interestPaise).toBe(rs(24000));
  });

  test('D: fixed interest ₹15,000 → EMI 9,583.33, last 9,583.37', () => {
    const s = loanA({ interest: { mode: 'amount', amountPaise: rs(15000) } });
    expect(s.interestPaise).toBe(rs(15000));
    expect(s.installments[0].totalPaise).toBe(rs(9583.33));
    expect(s.installments[11].totalPaise).toBe(rs(9583.37));
    expectExact(s);
  });

  test('daily: ₹10,000, 3% per month, 60 kishte every day → ₹600, kisht 176.67, last 176.47', () => {
    const s = buildSchedule({
      kind: 'emi',
      principalPaise: rs(10000),
      givenOn: '2027-01-01',
      interest: { mode: 'rate', method: 'flat', rateBps: 300, ratePer: 'month' },
      emi: { count: 60, frequency: 'daily' },
    });
    expect(s.interestDays).toBe(60);
    expect(s.interestPaise).toBe(rs(600));
    expect(s.installments[0].totalPaise).toBe(rs(176.67));
    expect(s.installments[59].totalPaise).toBe(rs(176.47));
    expectExact(s);
  });

  test('daily skipping Sundays: interest on calendar days to the last kisht (P1)', () => {
    const s = buildSchedule({
      kind: 'emi',
      principalPaise: rs(10000),
      givenOn: '2026-12-03',
      interest: { mode: 'rate', method: 'flat', rateBps: 300, ratePer: 'month' },
      emi: { count: 12, frequency: 'daily', weekdays: [1, 2, 3, 4, 5, 6] },
    });
    // 12 working days from 4 Dec skip 6 and 13 Dec → last kisht 17 Dec = 14 days
    expect(s.lastDueOn).toBe('2026-12-17');
    expect(s.interestDays).toBe(14);
    expect(s.interestPaise).toBe(rs(140)); // 10,000 × 3% × 14/30
    expectExact(s);
  });

  test('weekly: 10 weeks at 1% per week', () => {
    const s = buildSchedule({
      kind: 'emi',
      principalPaise: rs(20000),
      givenOn: '2026-12-03',
      interest: { mode: 'rate', method: 'flat', rateBps: 100, ratePer: 'week' },
      emi: { count: 10, frequency: 'weekly' },
    });
    expect(s.interestDays).toBe(70);
    expect(s.interestPaise).toBe(rs(2000));
    expect(s.installments[0].totalPaise).toBe(rs(2200));
    expectExact(s);
  });

  test('interest switched off: kishte are principal only', () => {
    const s = loanA({ interest: { mode: 'none' } });
    expect(s.interestPaise).toBe(0);
    expect(s.installmentsTotalPaise).toBe(rs(100000));
    expectExact(s);
  });

  test('0% rate is allowed (interest-free loan)', () => {
    const s = loanA({ interest: { mode: 'rate', method: 'flat', rateBps: 0, ratePer: 'month' } });
    expect(s.interestPaise).toBe(0);
    expectExact(s);
  });

  test('one kisht only', () => {
    const s = loanA({ emi: { count: 1, frequency: 'monthly' } });
    expect(s.installments).toEqual([
      { no: 1, dueOn: '2027-01-03', principalPaise: rs(100000), interestPaise: rs(18000), totalPaise: rs(118000) },
    ]);
  });

  test('upfront interest: ₹18,000 taken at payout, kishte are principal only', () => {
    const s = loanA({ upfrontInterest: true });
    expect(s.upfrontInterestPaise).toBe(rs(18000));
    expect(s.installmentsTotalPaise).toBe(rs(100000));
    expect(s.installments[0]).toMatchObject({ totalPaise: rs(8333.33), interestPaise: 0 });
    expect(s.installments[11].totalPaise).toBe(rs(8333.37));
    expectExact(s);
  });
});

// ---------------------------------------------------------------------------
describe('EMI reducing', () => {
  const reducing2pm = { mode: 'rate', method: 'reducing', rateBps: 200, ratePer: 'month' };

  test('C: ₹1,00,000, 2% per month, 12 monthly → EMI 9,455.96, interest 13,471.53', () => {
    const s = loanA({ interest: reducing2pm });
    expect(s.method).toBe('reducing');
    expect(s.installments[0]).toMatchObject({ totalPaise: rs(9455.96), interestPaise: rs(2000), principalPaise: rs(7455.96) });
    expect(s.installments[1]).toMatchObject({ interestPaise: rs(1850.88), principalPaise: rs(7605.08) });
    expect(s.installments[11]).toMatchObject({ totalPaise: rs(9455.97), interestPaise: rs(185.41), principalPaise: rs(9270.56) });
    expect(s.interestPaise).toBe(rs(13471.53));
    expect(s.installmentsTotalPaise).toBe(rs(113471.53));
    expectExact(s);
  });

  test('interest part goes down every kisht', () => {
    const s = loanA({ interest: reducing2pm });
    for (let k = 1; k < s.installments.length; k += 1) {
      expect(s.installments[k].interestPaise).toBeLessThan(s.installments[k - 1].interestPaise);
    }
  });

  test('24% per year reducing equals 2% per month', () => {
    const a = loanA({ interest: reducing2pm });
    const b = loanA({ interest: { ...reducing2pm, rateBps: 2400, ratePer: 'year' } });
    expect(b.installments).toEqual(a.installments);
  });

  test('reducing costs less than flat at the same rate', () => {
    const flat = loanA({ interest: { ...reducing2pm, method: 'flat' } });
    const red = loanA({ interest: reducing2pm });
    expect(red.interestPaise).toBeLessThan(flat.interestPaise);
  });

  test('reducing with 0% splits the principal evenly (no divide by zero)', () => {
    const s = loanA({ interest: { ...reducing2pm, rateBps: 0 } });
    expect(s.interestPaise).toBe(0);
    expect(s.installments[0].totalPaise).toBe(rs(8333.33));
    expectExact(s);
  });

  test('weekly reducing uses the monthly rate × 7/30 per kisht', () => {
    const s = buildSchedule({
      kind: 'emi',
      principalPaise: rs(30000),
      givenOn: '2026-12-03',
      interest: { mode: 'rate', method: 'reducing', rateBps: 300, ratePer: 'month' },
      emi: { count: 10, frequency: 'weekly' },
    });
    // first kisht interest = 30,000 × 3% × 7/30 = ₹210
    expect(s.installments[0].interestPaise).toBe(rs(210));
    expectExact(s);
  });
});

// ---------------------------------------------------------------------------
describe('one-time loan', () => {
  test('₹50,000, 2% per month, 3 Dec → 3 Mar = ₹53,000 on 3 Mar', () => {
    const s = buildSchedule({
      kind: 'one_time',
      principalPaise: rs(50000),
      givenOn: '2026-12-03',
      dueOn: '2027-03-03',
      interest: { mode: 'rate', method: 'flat', rateBps: 200, ratePer: 'month' },
    });
    expect(s.interestDays).toBe(90);
    expect(s.installments).toEqual([
      { no: 1, dueOn: '2027-03-03', principalPaise: rs(50000), interestPaise: rs(3000), totalPaise: rs(53000) },
    ]);
  });

  test('part month counts its days: 3 Dec → 18 Jan = 1 month 15 days', () => {
    const s = buildSchedule({
      kind: 'one_time',
      principalPaise: rs(50000),
      givenOn: '2026-12-03',
      dueOn: '2027-01-18',
      interest: { mode: 'rate', method: 'flat', rateBps: 200, ratePer: 'month' },
    });
    expect(s.interestDays).toBe(45);
    expect(s.interestPaise).toBe(rs(1500));
  });

  test.each([
    [{ dueOn: '2026-12-03' }, 'after the loan date'],
    [{ dueOn: '2026-11-30' }, 'after the loan date'],
    [{ dueOn: 'soon' }, 'not a valid date'],
    [{ dueOn: '2027-03-03', interest: { mode: 'rate', method: 'reducing', rateBps: 200, ratePer: 'month' } }, 'flat'],
  ])('rejected: %o', (extra, message) => {
    expect(() => buildSchedule({
      kind: 'one_time',
      principalPaise: rs(50000),
      givenOn: '2026-12-03',
      interest: { mode: 'rate', method: 'flat', rateBps: 200, ratePer: 'month' },
      ...extra,
    })).toThrow(message);
  });
});

// ---------------------------------------------------------------------------
describe('schedule input checks', () => {
  test.each([
    [{ principalPaise: 0 }, 'more than 0'],
    [{ principalPaise: -100 }, 'more than 0'],
    [{ principalPaise: 100.5 }, 'more than 0'],
    [{ principalPaise: rs(100000000) + 1 }, 'too large'],
    [{ givenOn: '2026-02-30' }, 'not a valid date'],
    [{ kind: 'byaj' }, 'no fixed schedule'],
    [{ kind: 'gold' }, 'EMI or one-time'],
    [{ interest: { mode: 'rate', method: 'flat', rateBps: 10001, ratePer: 'month' } }, 'between 0% and 100%'],
    [{ interest: { mode: 'rate', method: 'flat', rateBps: -1, ratePer: 'month' } }, 'between 0% and 100%'],
    [{ interest: { mode: 'rate', method: 'flat', rateBps: 200, ratePer: 'day' } }, 'per year, month or week'],
    [{ interest: { mode: 'rate', method: 'reducing', rateBps: 1800, ratePer: 'loan' } }, 'Reducing interest needs'],
    [{ interest: { mode: 'amount', method: 'reducing', amountPaise: 100 } }, 'always flat'],
    [{ interest: { mode: 'amount', amountPaise: -1 } }, '0 or more'],
    [{ interest: { mode: 'magic' } }, 'Unknown interest mode'],
    [{ interest: { mode: 'rate', method: 'compound', rateBps: 200, ratePer: 'month' } }, 'flat or reducing'],
    [{ upfrontInterest: true, interest: { mode: 'rate', method: 'reducing', rateBps: 200, ratePer: 'month' } }, 'only for flat'],
  ])('rejected: %o', (extra, message) => {
    expect(() => loanA(extra)).toThrow(message);
  });

  test('₹10 crore is the largest loan and stays exact', () => {
    const s = loanA({ principalPaise: rs(100000000) });
    expect(s.interestPaise).toBe(rs(18000000));
    expectExact(s);
  });
});

// ---------------------------------------------------------------------------
describe('exact totals for many loans (no paisa lost)', () => {
  test('tiny loan where normal rounding would break still adds up', () => {
    // 10 paise + 1 paisa interest over 3 kishte
    const rows = splitFlat(10, 1, 3);
    expect(rows.reduce((t, r) => t + r.totalPaise, 0)).toBe(11);
    expect(rows.reduce((t, r) => t + r.principalPaise, 0)).toBe(10);
    expect(rows.reduce((t, r) => t + r.interestPaise, 0)).toBe(1);
    for (const r of rows) expect(r.principalPaise).toBeGreaterThanOrEqual(0);
  });

  test('every kisht is at least 1 paisa: ₹0.50 in 50 kishte works, in 51 is rejected', () => {
    const input = {
      kind: 'emi', principalPaise: 50, givenOn: '2026-12-03',
      interest: { mode: 'none' }, emi: { count: 50, frequency: 'daily' },
    };
    expectExact(buildSchedule(input));
    expect(() => buildSchedule({ ...input, emi: { count: 51, frequency: 'daily' } }))
      .toThrow('too small for this many kishte');
  });

  const amounts = [rs(1), rs(999.99), rs(12345.67), rs(100000), rs(7777777.77)];
  const counts = { daily: [1, 7, 100, 365], weekly: [1, 13, 52], monthly: [1, 5, 12, 36, 240] };
  const interests = [
    { mode: 'none' },
    { mode: 'rate', method: 'flat', rateBps: 1800, ratePer: 'loan' },
    { mode: 'rate', method: 'flat', rateBps: 333, ratePer: 'month' },
    { mode: 'rate', method: 'flat', rateBps: 2750, ratePer: 'year' },
    { mode: 'rate', method: 'reducing', rateBps: 150, ratePer: 'month' },
    { mode: 'rate', method: 'reducing', rateBps: 1999, ratePer: 'year' },
    { mode: 'amount', amountPaise: rs(1234.56) },
  ];

  test('every combination of amount × frequency × count × interest adds up', () => {
    let checked = 0;
    for (const principalPaise of amounts) {
      for (const [frequency, list] of Object.entries(counts)) {
        for (const count of list) {
          for (const interest of interests) {
            const input = {
              kind: 'emi', principalPaise, givenOn: '2026-12-31', interest, emi: { count, frequency },
            };
            if (principalPaise < count) {
              expect(() => buildSchedule(input)).toThrow('too small');
            } else if (principalPaise <= rs(1)) {
              // ₹1 over many reducing kishte can run out of whole paise: either exact or rejected
              try {
                expectExact(buildSchedule(input));
              } catch (err) {
                expect(err.message).toMatch('too small');
              }
            } else {
              expectExact(buildSchedule(input));
            }
            checked += 1;
          }
        }
      }
    }
    expect(checked).toBe(amounts.length * 12 * interests.length);
  });
});

// ---------------------------------------------------------------------------
describe('charges and payout', () => {
  const P = rs(100000);

  test('processing fee 2.5% cut from payout → ₹97,500 in hand', () => {
    const r = computePayout({ principalPaise: P, charges: [{ name: 'Processing fee', percentBps: 250 }] });
    expect(r).toEqual({
      charges: [{ name: 'Processing fee', amountPaise: rs(2500) }],
      chargesPaise: rs(2500),
      deductedPaise: rs(2500),
      pendingChargesPaise: 0,
      payoutPaise: rs(97500),
    });
  });

  test('collected separately → full ₹1,00,000 in hand, ₹2,500 pending', () => {
    const r = computePayout({
      principalPaise: P, collection: 'separate', charges: [{ name: 'Processing fee', amountPaise: rs(2500) }],
    });
    expect(r.payoutPaise).toBe(P);
    expect(r.pendingChargesPaise).toBe(rs(2500));
  });

  test('several charges add up: 2,500 + 500 + 200 → ₹96,800 in hand', () => {
    const r = computePayout({
      principalPaise: P,
      charges: [
        { name: 'Processing fee', amountPaise: rs(2500) },
        { name: 'Insurance', amountPaise: rs(500) },
        { name: 'Document charges', amountPaise: rs(200) },
      ],
    });
    expect(r.payoutPaise).toBe(rs(96800));
  });

  test('upfront interest + fee → ₹79,500 in hand', () => {
    const r = computePayout({
      principalPaise: P,
      charges: [{ name: 'Processing fee', percentBps: 250 }],
      upfrontInterestPaise: loanA({ upfrontInterest: true }).upfrontInterestPaise,
    });
    expect(r.payoutPaise).toBe(rs(79500));
  });

  test('upfront interest is cut even when charges are collected separately', () => {
    const r = computePayout({
      principalPaise: P, collection: 'separate',
      charges: [{ name: 'Processing fee', amountPaise: rs(2500) }], upfrontInterestPaise: rs(18000),
    });
    expect(r.payoutPaise).toBe(rs(82000));
  });

  test('no charges → full amount', () => {
    expect(computePayout({ principalPaise: P }).payoutPaise).toBe(P);
  });

  test.each([
    [{ charges: [{ name: 'Fee', amountPaise: rs(100000) }] }, 'less than the loan amount'],
    [{ charges: [{ name: 'Fee', amountPaise: rs(90000) }], upfrontInterestPaise: rs(10000) }, 'less than the loan amount'],
    [{ charges: [{ name: 'Fee', amountPaise: rs(10), percentBps: 100 }] }, 'not both'],
    [{ charges: [{ name: 'Fee' }] }, 'not both'],
    [{ charges: [{ name: 'Fee', amountPaise: -5 }] }, '0 or more'],
    [{ charges: [{ name: 'Fee', percentBps: 10001 }] }, 'between 0% and 100%'],
    [{ charges: [{ name: ' ', amountPaise: 5 }] }, 'needs a name'],
    [{ charges: [{ name: 'Fee', amountPaise: 5 }, { name: 'fee', amountPaise: 5 }] }, 'added twice'],
    [{ collection: 'later' }, 'collected separately'],
  ])('rejected: %o', (extra, message) => {
    expect(() => computePayout({ principalPaise: P, ...extra })).toThrow(message);
  });
});

// ---------------------------------------------------------------------------
describe('byaj loan', () => {
  test('₹50,000 at 2% per month → ₹1,000 a month, ₹500 for 15 days', () => {
    const base = { basePaise: rs(50000), rateBps: 200, ratePeriod: 'month' };
    expect(byajInterestPaise({ ...base, days: 30 })).toBe(rs(1000));
    expect(byajInterestPaise({ ...base, days: 15 })).toBe(rs(500));
    expect(byajInterestPaise({ ...base, days: 0 })).toBe(0);
  });

  test('after ₹20,000 principal returned, byaj on ₹30,000 = ₹600 a month', () => {
    expect(byajInterestPaise({ basePaise: rs(30000), rateBps: 200, ratePeriod: 'month', days: 30 })).toBe(rs(600));
  });

  test('yearly rate: 24% a year = 2% a month', () => {
    expect(byajInterestPaise({ basePaise: rs(50000), rateBps: 2400, ratePeriod: 'year', days: 30 })).toBe(rs(1000));
  });

  test('byaj due every month on the loan date, month end kept', () => {
    expect(byajDueDates('2026-12-03', '2027-03-02')).toEqual(['2027-01-03', '2027-02-03']);
    expect(byajDueDates('2026-12-31', '2027-03-31')).toEqual(['2027-01-31', '2027-02-28', '2027-03-31']);
    expect(byajDueDates('2026-12-03', '2026-12-20')).toEqual([]);
  });
});

// ---------------------------------------------------------------------------
describe('interest days rule', () => {
  test('monthly and one-time count calendar months; daily and weekly count days', () => {
    expect(interestDays({ frequency: 'monthly', givenOn: '2026-12-03', lastDueOn: '2027-12-03' })).toBe(360);
    expect(interestDays({ frequency: 'monthly', givenOn: '2027-01-31', lastDueOn: '2027-02-28' })).toBe(30);
    expect(interestDays({ frequency: 'daily', givenOn: '2026-12-03', lastDueOn: '2027-12-03' })).toBe(365);
    expect(interestDays({ frequency: 'weekly', givenOn: '2026-12-03', lastDueOn: '2026-12-31' })).toBe(28);
  });
});
