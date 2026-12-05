const LOAN_STATUS = Object.freeze({
  ACTIVE: 'active',
  CLOSED: 'closed', // fully paid (or settled early)
  CANCELLED: 'cancelled', // entered by mistake, cancelled before any payment
});

// How often the quoted rate applies: 2 + "month" = 2% per month.
const RATE_PERIOD = Object.freeze({
  MONTH: 'month',
  YEAR: 'year',
});

// What the interest is charged on.
const INTEREST_TYPE = Object.freeze({
  REDUCING: 'reducing', // on remaining principal (recommended)
  FLAT: 'flat', // on the original amount, until closed
});

// Interest counting rule: day-wise with a 30-day month (a year = 12 x 30 = 360 days).
const DAYS_PER_MONTH = 30;

module.exports = { LOAN_STATUS, RATE_PERIOD, INTEREST_TYPE, DAYS_PER_MONTH };
