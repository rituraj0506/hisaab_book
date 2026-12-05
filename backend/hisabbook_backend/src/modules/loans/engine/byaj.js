/**
 * Byaj loans: no fixed end, interest day-wise on the principal still left (30-day month),
 * byaj due every month on the loan date. Tracker section 3.4.
 */
const { divRoundHalfUp, BPS_PER_UNIT } = require('./money');
const { addMonths, addDays, dayOfMonth, daysBetween } = require('./dates');

const DAYS_PER_MONTH = 30;
const MONTHS_PER = Object.freeze({ month: 1, year: 12 });

/**
 * Simple interest in paise for `days` days:
 *   per month: base × rate × days / 30
 *   per year:  base × rate × days / 360
 */
function byajInterestPaise({ basePaise, rateBps, ratePeriod, days }) {
  if (days <= 0 || basePaise <= 0) return 0;
  const months = BigInt(MONTHS_PER[ratePeriod] ?? 1);
  const numerator = BigInt(basePaise) * BigInt(rateBps) * BigInt(days);
  const denominator = BigInt(BPS_PER_UNIT) * BigInt(DAYS_PER_MONTH) * months;
  return Number(divRoundHalfUp(numerator, denominator));
}

/** Monthly byaj due dates after the loan date, up to and including `upto`. */
function byajDueDates(givenOn, upto) {
  const anchor = dayOfMonth(givenOn);
  const dates = [];
  for (let k = 1; ; k += 1) {
    const d = addMonths(givenOn, k, anchor);
    if (d > upto) return dates;
    dates.push(d);
  }
}

/**
 * Total byaj counted from the loan date up to `upto` ("YYYY-MM-DD"), following the principal
 * as it changed: `history` = [{ on: 'YYYY-MM-DD', outstandingPaise }] after each principal
 * payment, oldest first. `flat` = byaj always on the original amount.
 */
function byajAccruedPaise({ startOn, principalPaise, rateBps, ratePeriod, flat, history = [] }, upto) {
  const segments = [{ on: startOn, outstandingPaise: principalPaise }, ...history];
  let total = 0;
  for (let i = 0; i < segments.length; i += 1) {
    const from = segments[i].on;
    const next = segments[i + 1]?.on;
    const to = next && next < upto ? next : upto;
    if (to <= from) continue;
    total += byajInterestPaise({
      basePaise: flat ? principalPaise : segments[i].outstandingPaise,
      rateBps,
      ratePeriod,
      days: daysBetween(from, to),
    });
  }
  return total;
}

/**
 * Byaj months that are late on `today`: a month's due date has passed and the byaj counted up
 * to that date is more than all byaj paid so far. Returns { count, amountPaise, oldestDueOn }.
 */
function byajLate(terms, interestPaidPaise, today) {
  const yesterday = addDays(today, -1);
  let count = 0;
  let amountPaise = 0;
  let oldestDueOn = null;
  for (const d of byajDueDates(terms.startOn, yesterday)) {
    const unpaid = byajAccruedPaise(terms, d) - interestPaidPaise;
    if (unpaid > 0) {
      count += 1;
      amountPaise = unpaid; // up to the latest due date
      oldestDueOn = oldestDueOn ?? d;
    }
  }
  return { count, amountPaise, oldestDueOn };
}

module.exports = {
  DAYS_PER_MONTH,
  byajInterestPaise,
  byajDueDates,
  byajAccruedPaise,
  byajLate,
};
