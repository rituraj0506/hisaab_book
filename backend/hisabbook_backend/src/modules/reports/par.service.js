/**
 * Portfolio at Risk (tracker section 3.10, decision P11 = what the borrower still owes).
 *
 *  - Loan book = balance (total still owed) of every open loan.
 *  - Days late of a loan = days from its oldest unpaid kisht / byaj month (same as the loan
 *    screen; due today is 0 days, edge case 32; a part-paid old kisht keeps it late, 33).
 *  - PAR N+ = balance of loans N or more days late ÷ loan book × 100. The whole balance of a
 *    late loan is at risk, not only the late kisht.
 *  - Buckets: not late, 1–30, 31–60, 61–90, 91–180, 180+ days.
 *  - Book 0 → every % is 0 (edge case 31). Cancelled / closed loans never count (30).
 */
const { todayInIndia } = require('../loans/loan.validation');
const { openLoanRows } = require('../collections/collection.service');
const { dealerCondition } = require('../loans/loan.dealer');

const PAR_DAYS = [1, 30, 90];
const BUCKETS = Object.freeze([
  { key: 'current', label: 'Not late', from: 0, to: 0 },
  { key: '1-30', label: '1–30 days', from: 1, to: 30 },
  { key: '31-60', label: '31–60 days', from: 31, to: 60 },
  { key: '61-90', label: '61–90 days', from: 61, to: 90 },
  { key: '91-180', label: '91–180 days', from: 91, to: 180 },
  { key: '180+', label: '180+ days', from: 181, to: Infinity },
]);
const BUCKET_KEYS = BUCKETS.map((b) => b.key);

const toRupees = (paise) => paise / 100;
const toPaise = (rupees) => Math.round(rupees * 100);
/** % with one decimal, 0 when there is no book. */
const percent = (part, whole) => (whole > 0 ? Math.round((part * 1000) / whole) / 10 : 0);

const bucketOf = (days) => BUCKETS.find((b) => days >= b.from && days <= b.to);

function matches(loan, search) {
  if (!search) return true;
  const q = search.toLowerCase();
  const b = loan.borrower ?? {};
  return [b.name, b.mobile, loan.loanNumber].some((v) => v && v.toLowerCase().includes(q));
}

/**
 * GET /reports/par?bucket=&search=
 * Totals always cover every open loan; `bucket` / `search` only narrow the list of loans.
 * Without a bucket the list is every late loan.
 */
async function getPar(ownerId, { bucket, search, assignedTo }) {
  const today = todayInIndia();
  // A dealer chosen: the whole report (book, PAR, buckets, list) is about that dealer's loans.
  const loanFilter = assignedTo ? dealerCondition(assignedTo) : {};
  const rows = (await openLoanRows(ownerId, today, today, { loanFilter, withAddress: true })).map((r) => ({
    loan: r.loan,
    days: r.loan.daysOverdue,
    balancePaise: toPaise(r.loan.totalOutstanding),
    overduePaise: r.overdue.amountPaise,
  }));
  const bookPaise = rows.reduce((t, r) => t + r.balancePaise, 0);

  const par = PAR_DAYS.map((days) => {
    const late = rows.filter((r) => r.days >= days);
    const amount = late.reduce((t, r) => t + r.balancePaise, 0);
    return { days, count: late.length, amount: toRupees(amount), percent: percent(amount, bookPaise) };
  });

  const buckets = BUCKETS.map((b) => {
    const inIt = rows.filter((r) => bucketOf(r.days) === b);
    const balance = inIt.reduce((t, r) => t + r.balancePaise, 0);
    return {
      key: b.key,
      label: b.label,
      count: inIt.length,
      overdueAmount: toRupees(inIt.reduce((t, r) => t + r.overduePaise, 0)),
      balance: toRupees(balance),
      percent: percent(balance, bookPaise),
    };
  });

  const items = rows
    .filter((r) => (bucket ? bucketOf(r.days).key === bucket : r.days > 0) && matches(r.loan, search))
    .sort((a, b) => b.days - a.days || b.balancePaise - a.balancePaise)
    .map((r) => ({
      loan: r.loan,
      days: r.days,
      bucket: bucketOf(r.days).key,
      overdueAmount: toRupees(r.overduePaise),
      balance: toRupees(r.balancePaise),
    }));

  return {
    asOf: today,
    loanBook: { amount: toRupees(bookPaise), count: rows.length },
    par,
    buckets,
    bucket: bucket ?? null,
    assignedTo: assignedTo ?? null,
    items,
  };
}

module.exports = { getPar, bucketOf, BUCKETS, BUCKET_KEYS, PAR_DAYS };
