/**
 * Repayment schedule for EMI and One-time loans (pure functions, no database).
 * Rules and worked examples: trackers/working_on/LOANS_EMI_COLLECTIONS_TRACKER.md, section 3.
 */
const ApiError = require('../../../utils/ApiError');
const { BPS_PER_UNIT, divRoundHalfUp, mulDivRound } = require('./money');
const { isValidDate, addDays, addMonths, daysBetween, weekday, dayOfMonth, monthsAndDays } =
  require('./dates');

const LOAN_KIND = Object.freeze({ EMI: 'emi', ONE_TIME: 'one_time', BYAJ: 'byaj' });
const FREQUENCY = Object.freeze({ DAILY: 'daily', WEEKLY: 'weekly', MONTHLY: 'monthly' });
const INTEREST_MODE = Object.freeze({ NONE: 'none', RATE: 'rate', AMOUNT: 'amount' });
// What the rate is "per": once on the loan amount, or per year / month / week of the loan.
const RATE_PER = Object.freeze({ LOAN: 'loan', YEAR: 'year', MONTH: 'month', WEEK: 'week' });
const METHOD = Object.freeze({ FLAT: 'flat', REDUCING: 'reducing' });

const DAYS_PER = Object.freeze({ year: 360, month: 30, week: 7 }); // 30-day month rule
const KISHT_DAYS = Object.freeze({ daily: 1, weekly: 7, monthly: 30 });
const MAX_COUNT = Object.freeze({ daily: 365, weekly: 520, monthly: 240 });
const MAX_PRINCIPAL_PAISE = 10_000_000_000; // ₹10 crore
const MAX_RATE_BPS = 10000; // 100% per period
const ALL_WEEKDAYS = Object.freeze([0, 1, 2, 3, 4, 5, 6]);

const bad = (message) => ApiError.badRequest(message);
const isWhole = (v) => Number.isSafeInteger(v);

// ---------------------------------------------------------------------------
// Kisht dates
// ---------------------------------------------------------------------------

/**
 * Due dates of every kisht.
 * - monthly: the loan date's day each month (or the day of a first due date chosen by hand);
 *   31st → last day of short months, and back to the 31st after
 * - weekly: every 7 days
 * - daily: every chosen weekday (0 = Sunday … 6 = Saturday)
 * First due date defaults to one period after the loan date.
 */
function dueDates({ frequency, count, givenOn, firstDueOn, weekdays }) {
  if (!Object.values(FREQUENCY).includes(frequency)) throw bad('Choose daily, weekly or monthly');
  if (!isWhole(count) || count < 1) throw bad('Number of EMIs must be at least 1');
  if (count > MAX_COUNT[frequency]) {
    throw bad(`At most ${MAX_COUNT[frequency]} ${frequency} EMIs`);
  }

  let days = ALL_WEEKDAYS;
  if (frequency === FREQUENCY.DAILY && weekdays !== undefined) {
    const valid = Array.isArray(weekdays) && weekdays.every((d) => isWhole(d) && d >= 0 && d <= 6);
    if (!valid) throw bad('Weekdays must be numbers 0 (Sunday) to 6 (Saturday)');
    if (weekdays.length === 0) throw bad('Choose at least one collection day');
    days = [...new Set(weekdays)];
  }
  const allowed = (ymd) => days.includes(weekday(ymd));

  let first = firstDueOn;
  if (first === undefined) {
    if (frequency === FREQUENCY.MONTHLY) first = addMonths(givenOn, 1);
    else if (frequency === FREQUENCY.WEEKLY) first = addDays(givenOn, 7);
    else {
      first = addDays(givenOn, 1);
      while (!allowed(first)) first = addDays(first, 1);
    }
  } else if (!isValidDate(first)) {
    throw bad('First EMI date is not a valid date');
  }
  if (first <= givenOn) throw bad('First EMI must be after the loan date');
  if (frequency === FREQUENCY.DAILY && !allowed(first)) {
    throw bad('First EMI date is not one of the chosen collection days');
  }

  const dates = [first];
  if (frequency === FREQUENCY.MONTHLY) {
    // Keep the day of the loan date (or of a first date chosen by hand) every month.
    // Not the day of an automatic first date: given 31 Jan, that is 28 Feb, and every
    // later kisht would then stay on the 28th (BUG-9).
    const auto = firstDueOn === undefined;
    const base = auto ? givenOn : first;
    const anchor = dayOfMonth(base);
    const offset = auto ? 1 : 0;
    for (let k = 1; k < count; k += 1) dates.push(addMonths(base, k + offset, anchor));
  } else if (frequency === FREQUENCY.WEEKLY) {
    for (let k = 1; k < count; k += 1) dates.push(addDays(first, 7 * k));
  } else {
    let d = first;
    while (dates.length < count) {
      d = addDays(d, 1);
      if (allowed(d)) dates.push(d);
    }
  }
  return dates;
}

/**
 * Length of the loan in "interest days" (30-day month), from the loan date to the last due date.
 * Monthly kishte and one-time loans count whole calendar months (12 months = 360 days, so
 * "2% a month for 12 months" is exactly 24%) plus leftover days. Daily and weekly kishte count
 * real calendar days (decision P1).
 */
function interestDays({ frequency, givenOn, lastDueOn }) {
  if (frequency === FREQUENCY.DAILY || frequency === FREQUENCY.WEEKLY) {
    return daysBetween(givenOn, lastDueOn);
  }
  const { months, days } = monthsAndDays(givenOn, lastDueOn);
  return months * DAYS_PER.month + days;
}

// ---------------------------------------------------------------------------
// Interest
// ---------------------------------------------------------------------------

function checkInterest(interest) {
  const mode = interest?.mode ?? INTEREST_MODE.NONE;
  if (!Object.values(INTEREST_MODE).includes(mode)) throw bad('Unknown interest mode');
  const method = interest?.method ?? METHOD.FLAT;
  if (!Object.values(METHOD).includes(method)) throw bad('Interest must be flat or reducing');

  if (mode === INTEREST_MODE.RATE) {
    const { rateBps, ratePer } = interest;
    if (!isWhole(rateBps) || rateBps < 0 || rateBps > MAX_RATE_BPS) {
      throw bad('Interest rate must be between 0% and 100%');
    }
    if (!Object.values(RATE_PER).includes(ratePer)) {
      throw bad('Interest rate must be on the loan amount, or per year, month or week');
    }
    if (method === METHOD.REDUCING && ratePer === RATE_PER.LOAN) {
      throw bad('Reducing interest needs a rate per year, month or week');
    }
  }
  if (mode === INTEREST_MODE.AMOUNT) {
    if (!isWhole(interest.amountPaise) || interest.amountPaise < 0) {
      throw bad('Interest amount must be 0 or more');
    }
    if (method === METHOD.REDUCING) throw bad('A fixed interest amount is always flat');
  }
  return { ...interest, mode, method };
}

/** Flat interest for the whole loan, in paise. */
function flatInterestPaise({ principalPaise, interest, days }) {
  if (interest.mode === INTEREST_MODE.NONE) return 0;
  if (interest.mode === INTEREST_MODE.AMOUNT) return interest.amountPaise;
  if (interest.ratePer === RATE_PER.LOAN) {
    return mulDivRound(principalPaise, interest.rateBps, BPS_PER_UNIT);
  }
  const num = BigInt(principalPaise) * BigInt(interest.rateBps) * BigInt(days);
  const den = BigInt(BPS_PER_UNIT) * BigInt(DAYS_PER[interest.ratePer]);
  return Number(divRoundHalfUp(num, den));
}

// ---------------------------------------------------------------------------
// Splitting into kishte
// ---------------------------------------------------------------------------

/**
 * Flat split: equal kishte of (principal + interest) / n rounded to the paisa; the last kisht
 * takes the leftover paise so the total is exact. Inside each kisht: principal / n, the rest
 * interest (last kisht again takes the leftover).
 */
function splitFlat(principalPaise, interestPaise, n) {
  const total = principalPaise + interestPaise;
  let emi = Number(divRoundHalfUp(BigInt(total), BigInt(n)));
  if (emi * (n - 1) >= total) emi = Math.floor(total / n); // tiny loans: keep the last kisht > 0
  const part = Number(divRoundHalfUp(BigInt(principalPaise), BigInt(n)));

  const lastTotal = total - emi * (n - 1);
  const lastPrincipal = principalPaise - part * (n - 1);
  const simpleWorks = emi >= part && lastPrincipal >= 0 && lastTotal >= lastPrincipal;

  const rows = [];
  if (simpleWorks) {
    for (let k = 1; k <= n; k += 1) {
      const last = k === n;
      const t = last ? lastTotal : emi;
      const p = last ? lastPrincipal : part;
      rows.push({ principalPaise: p, interestPaise: t - p, totalPaise: t });
    }
    return rows;
  }

  // Fallback for very small amounts: give each kisht interest in proportion to its size.
  let cumTotal = 0;
  let cumInterest = 0;
  for (let k = 1; k <= n; k += 1) {
    const t = k === n ? lastTotal : emi;
    cumTotal += t;
    const nextCumInterest = Number(
      divRoundHalfUp(BigInt(interestPaise) * BigInt(cumTotal), BigInt(total)),
    );
    const i = nextCumInterest - cumInterest;
    cumInterest = nextCumInterest;
    rows.push({ principalPaise: t - i, interestPaise: i, totalPaise: t });
  }
  return rows;
}

const SCALE = 10n ** 30n; // fixed-point precision for the EMI formula

/**
 * Reducing (bank style) EMI: EMI = P·r·(1+r)^n / ((1+r)^n − 1), r = rate per kisht.
 * Each kisht's interest is on the principal still left; the last kisht clears the rest exactly.
 */
function splitReducing(principalPaise, { rateBps, ratePer }, frequency, n) {
  if (rateBps === 0) return splitFlat(principalPaise, 0, n);
  // rate per kisht as a fraction rNum / rDen
  const rNum = BigInt(rateBps) * BigInt(KISHT_DAYS[frequency]);
  const rDen = BigInt(BPS_PER_UNIT) * BigInt(DAYS_PER[ratePer]);

  const rScaled = (rNum * SCALE) / rDen;
  let pow = SCALE;
  for (let k = 0; k < n; k += 1) pow = (pow * (SCALE + rScaled)) / SCALE;
  const emi = Number(
    divRoundHalfUp(BigInt(principalPaise) * rScaled * pow, (pow - SCALE) * SCALE),
  );

  const rows = [];
  let balance = principalPaise;
  for (let k = 1; k <= n; k += 1) {
    const i = Number(divRoundHalfUp(BigInt(balance) * rNum, rDen));
    const p = k === n ? balance : Math.min(emi - i, balance);
    balance -= p;
    if (p + i <= 0) throw bad('Loan amount is too small for this many EMIs'); // paise ran out
    rows.push({ principalPaise: p, interestPaise: i, totalPaise: p + i });
  }
  return rows;
}

// ---------------------------------------------------------------------------
// Public: full schedule
// ---------------------------------------------------------------------------

/**
 * Builds the schedule of an EMI or One-time loan.
 *
 * input = {
 *   kind: 'emi' | 'one_time',
 *   principalPaise, givenOn: 'YYYY-MM-DD',
 *   interest: { mode: 'none'|'rate'|'amount', method: 'flat'|'reducing',
 *               rateBps, ratePer: 'loan'|'year'|'month'|'week', amountPaise },
 *   emi: { count, frequency, firstDueOn?, weekdays?,     // kind 'emi'
 *          firstDueGrace? },  // first EMI later than usual: true = no interest for the extra days
 *   dueOn,                                               // kind 'one_time'
 *   upfrontInterest: false,                              // flat only: interest taken at payout
 * }
 */
function buildSchedule(input) {
  const { kind, principalPaise, givenOn } = input;
  if (kind === LOAN_KIND.BYAJ) throw bad('Byaj loans have no fixed schedule');
  if (!Object.values(LOAN_KIND).includes(kind)) throw bad('Choose EMI or one-time');
  if (!isWhole(principalPaise) || principalPaise <= 0) {
    throw bad('Loan amount must be more than 0');
  }
  if (principalPaise > MAX_PRINCIPAL_PAISE) throw bad('Loan amount is too large');
  if (!isValidDate(givenOn)) throw bad('Loan date is not a valid date');

  const interest = checkInterest(input.interest);
  const upfront = Boolean(input.upfrontInterest);
  if (upfront && interest.method === METHOD.REDUCING) {
    throw bad('Upfront interest is only for flat interest');
  }

  let dates;
  let frequency;
  let normalDates = null; // the dates with the usual first EMI, when the chosen one is later
  if (kind === LOAN_KIND.ONE_TIME) {
    if (interest.method === METHOD.REDUCING) throw bad('A one-time loan uses flat interest');
    if (!isValidDate(input.dueOn)) throw bad('Due date is not a valid date');
    if (input.dueOn <= givenOn) throw bad('Due date must be after the loan date');
    dates = [input.dueOn];
    frequency = FREQUENCY.MONTHLY; // counts whole months + days, like a monthly loan
  } else {
    const emi = input.emi ?? {};
    frequency = emi.frequency;
    dates = dueDates({ ...emi, givenOn });
    if (emi.firstDueOn !== undefined) {
      const usual = dueDates({ ...emi, givenOn, firstDueOn: undefined });
      if (dates[0] > usual[0]) normalDates = usual;
    }
    if (interest.method === METHOD.REDUCING && interest.mode === INTEREST_MODE.NONE) {
      interest.method = METHOD.FLAT; // no interest: nothing to reduce
    }
  }

  const n = dates.length;
  if (principalPaise < n) throw bad('Loan amount is too small for this many EMIs');
  const lastDueOn = dates[n - 1];
  const actualDays = interestDays({ frequency, givenOn, lastDueOn });
  // First EMI later than usual (owner, 16 Dec 2026): with grace the interest is for the days of
  // the usual schedule, so the EMI stays exactly what it is with the usual first date.
  const firstDueLateDays = normalDates ? daysBetween(normalDates[0], dates[0]) : 0;
  const grace = firstDueLateDays > 0 && Boolean(input.emi?.firstDueGrace);
  const days = grace
    ? interestDays({ frequency, givenOn, lastDueOn: normalDates[normalDates.length - 1] })
    : actualDays;
  // Does the choice change anything? Only flat interest charged per week / month / year.
  const graceMatters =
    firstDueLateDays > 0 &&
    interest.method === METHOD.FLAT &&
    interest.mode === INTEREST_MODE.RATE &&
    interest.ratePer !== RATE_PER.LOAN &&
    interest.rateBps > 0;

  let rows;
  let interestPaise;
  if (interest.method === METHOD.REDUCING) {
    rows = splitReducing(principalPaise, interest, frequency, n);
    interestPaise = rows.reduce((sum, r) => sum + r.interestPaise, 0);
  } else {
    interestPaise = flatInterestPaise({ principalPaise, interest, days });
    rows = splitFlat(principalPaise, upfront ? 0 : interestPaise, n);
  }

  const installments = rows.map((r, idx) => ({ no: idx + 1, dueOn: dates[idx], ...r }));
  return {
    kind,
    method: interest.method,
    principalPaise,
    interestPaise, // total interest of the loan
    upfrontInterestPaise: upfront ? interestPaise : 0, // taken at payout, not in the kishte
    installmentsTotalPaise: installments.reduce((sum, r) => sum + r.totalPaise, 0),
    installmentCount: n,
    firstDueOn: dates[0],
    lastDueOn,
    interestDays: days,
    firstDueLateDays, // how many days the first EMI is later than usual (0 = not later)
    graceMatters, // true when keeping or charging those days changes the interest
    graceDays: grace && graceMatters ? firstDueLateDays : 0, // days given without interest
    closesIn: monthsAndDays(givenOn, lastDueOn),
    installments,
  };
}

module.exports = {
  LOAN_KIND,
  FREQUENCY,
  INTEREST_MODE,
  RATE_PER,
  METHOD,
  MAX_COUNT,
  MAX_PRINCIPAL_PAISE,
  dueDates,
  interestDays,
  flatInterestPaise,
  splitFlat,
  splitReducing,
  buildSchedule,
};
