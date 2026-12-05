/**
 * Date-only helpers. Dates are "YYYY-MM-DD" strings (India dates, no time part);
 * maths is done on UTC midnight so daylight saving or time zones never shift a day.
 */

const MS_PER_DAY = 24 * 60 * 60 * 1000;
const DATE_RE = /^\d{4}-\d{2}-\d{2}$/;

/** True for a real calendar date such as "2028-02-29" (not "2027-02-29"). */
function isValidDate(ymd) {
  if (typeof ymd !== 'string' || !DATE_RE.test(ymd)) return false;
  const d = new Date(`${ymd}T00:00:00Z`);
  return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === ymd;
}

const toDate = (ymd) => new Date(`${ymd}T00:00:00Z`);
const toYmd = (date) => date.toISOString().slice(0, 10);

function addDays(ymd, days) {
  return toYmd(new Date(toDate(ymd).getTime() + days * MS_PER_DAY));
}

/** Days from `from` to `to` (negative if `to` is earlier). */
function daysBetween(from, to) {
  return Math.round((toDate(to).getTime() - toDate(from).getTime()) / MS_PER_DAY);
}

/** 0 = Sunday … 6 = Saturday. */
const weekday = (ymd) => toDate(ymd).getUTCDay();

const daysInMonth = (year, monthIndex) => new Date(Date.UTC(year, monthIndex + 1, 0)).getUTCDate();

/**
 * Same day `months` later. If that month is shorter, the last day of the month:
 * 31 Jan + 1 = 28 Feb (29 in a leap year). `anchorDay` keeps the original day across
 * short months: 31 Jan → 28 Feb → 31 Mar (pass anchorDay 31 for each step).
 */
function addMonths(ymd, months, anchorDay) {
  const d = toDate(ymd);
  const day = anchorDay ?? d.getUTCDate();
  const total = d.getUTCFullYear() * 12 + d.getUTCMonth() + months;
  const year = Math.floor(total / 12);
  const monthIndex = total - year * 12;
  const clamped = Math.min(day, daysInMonth(year, monthIndex));
  return toYmd(new Date(Date.UTC(year, monthIndex, clamped)));
}

const dayOfMonth = (ymd) => toDate(ymd).getUTCDate();

/**
 * Whole calendar months and leftover days from `from` to `to` (to >= from).
 * 3 Dec 2026 → 3 Dec 2027 = { months: 12, days: 0 }; 31 Jan → 28 Feb = { months: 1, days: 0 }.
 */
function monthsAndDays(from, to) {
  const anchor = dayOfMonth(from);
  let months = 0;
  while (addMonths(from, months + 1, anchor) <= to) months += 1;
  return { months, days: daysBetween(addMonths(from, months, anchor), to) };
}

module.exports = {
  isValidDate,
  addDays,
  addMonths,
  daysBetween,
  weekday,
  dayOfMonth,
  monthsAndDays,
};
