/**
 * Collections (tracker step 7): which open loans have money late, due today, or coming up in
 * the next few days, and how much was collected today. Every number comes from the same maths
 * as the loan screen (toLoanResponse, effectiveKishte, byaj ledger), so the list and the loan
 * always agree.
 */
const mongoose = require('mongoose');
const ApiError = require('../../utils/ApiError');
const Loan = require('../loans/loan.model');
const Transaction = require('../transactions/transaction.model');
const { LOAN_STATUS } = require('../../constants/loan_status');
const { effectiveKishte, byajTerms } = require('../loans/loan.penalty');
const { cleanNumber } = require('../loans/loan.asset');
const { todayInIndia } = require('../loans/loan.validation');
const {
  toLoanResponse,
  kishtDuePaise,
  byajOwedPaise,
  formatDate,
} = require('../loans/loan.service');
const { LOAN_KIND, addDays, byajDueDates, byajLate } = require('../loans/engine');

const VIEW = Object.freeze({ TODAY: 'today', OVERDUE: 'overdue', UPCOMING: 'upcoming' });

const toRupees = (paise) => paise / 100;
const parseDate = (ymd) => new Date(`${ymd}T00:00:00Z`);

/** EMI / one-time loan: due today and coming up (to `until`, inclusive), in paise. */
function scheduleDues(loan, today, until) {
  const dueToday = { amountPaise: 0, count: 0 };
  const upcoming = { amountPaise: 0, count: 0, nextDueOn: null };
  for (const k of effectiveKishte(loan, today)) {
    const due = kishtDuePaise(k);
    if (due <= 0) continue;
    const on = formatDate(k.dueOn);
    if (on === today) {
      dueToday.amountPaise += due;
      dueToday.count += 1;
    } else if (on > today && on <= until) {
      upcoming.amountPaise += due;
      upcoming.count += 1;
      upcoming.nextDueOn = upcoming.nextDueOn ?? on;
    }
  }
  return { dueToday, upcoming };
}

/**
 * Byaj loan: the month's byaj falls due on the loan date each month. Due today = byaj owed
 * now less the part already late; coming up = byaj that will be owed on the last due date in
 * the window, less what is late or due today (the principal left stays as it is now).
 */
function byajDues(loan, today, until) {
  const terms = byajTerms(loan);
  const lateByaj = byajLate(terms, loan.interestPaidTotalPaise ?? 0, today).amountPaise;
  const owedNow = byajOwedPaise(loan, today);
  const isDueDay = byajDueDates(terms.startOn, today).at(-1) === today;
  const todayPaise = isDueDay ? Math.max(0, owedNow - lateByaj) : 0;
  const dueToday = { amountPaise: todayPaise, count: todayPaise > 0 ? 1 : 0 };

  const ahead = byajDueDates(terms.startOn, until).filter((d) => d > today);
  const upcoming = { amountPaise: 0, count: 0, nextDueOn: null };
  if (ahead.length) {
    const owedThen = byajOwedPaise(loan, ahead.at(-1));
    const amount = Math.max(0, owedThen - lateByaj - todayPaise);
    if (amount > 0) {
      upcoming.amountPaise = amount;
      upcoming.count = ahead.length;
      upcoming.nextDueOn = ahead[0];
    }
  }
  return { dueToday, upcoming };
}

/** One open loan's collection row (amounts in paise until the end). */
function collectionRow(loan, today, until) {
  const kind = loan.kind ?? LOAN_KIND.BYAJ;
  const summary = toLoanResponse(loan, parseDate(today), { withInstallments: false });
  const { dueToday, upcoming } = kind === LOAN_KIND.BYAJ
    ? byajDues(loan, today, until)
    : scheduleDues(loan, today, until);
  const overduePaise = Math.round(summary.overdueAmount * 100);
  // Byaj loans have no charges left to take (they are cut at payout); P13 for the others.
  const chargesPaise = kind === LOAN_KIND.BYAJ ? 0 : loan.pendingChargesPaise ?? 0;
  // Penalty is shown apart and collected on its own (owner, 6 Dec 2026), never in "collect now".
  const penaltyPaise = Math.round((summary.penaltyLeft ?? 0) * 100);
  return {
    loan: summary,
    overdue: { amountPaise: overduePaise, count: summary.overdueCount, days: summary.daysOverdue },
    dueToday,
    upcoming,
    chargesPaise,
    penaltyPaise,
    collectNowPaise: chargesPaise + overduePaise + dueToday.amountPaise,
  };
}

function inView(row, view) {
  if (view === VIEW.OVERDUE) return row.overdue.amountPaise > 0;
  if (view === VIEW.TODAY) return row.dueToday.amountPaise > 0;
  return row.upcoming.amountPaise > 0;
}

const nameOf = (row) => (row.loan.borrower?.name ?? '').toLowerCase();

const byId = (a, b) => (a.loan.id < b.loan.id ? -1 : a.loan.id > b.loan.id ? 1 : 0);
const byName = (a, b) => (nameOf(a) < nameOf(b) ? -1 : nameOf(a) > nameOf(b) ? 1 : 0);

// Every order ends with the loan id, so it is total and a page cursor never skips or repeats.
// (Plain < / > instead of localeCompare: the same order on every server.)
const SORT = {
  [VIEW.OVERDUE]: (a, b) =>
    b.overdue.days - a.overdue.days || b.overdue.amountPaise - a.overdue.amountPaise
    || byName(a, b) || byId(a, b),
  [VIEW.TODAY]: (a, b) => byName(a, b) || byId(a, b),
  [VIEW.UPCOMING]: (a, b) =>
    (a.upcoming.nextDueOn < b.upcoming.nextDueOn ? -1 : a.upcoming.nextDueOn > b.upcoming.nextDueOn ? 1 : 0)
    || byName(a, b) || byId(a, b),
};

/** Page cursor = where the last item stood in the order (base64url JSON). */
function cursorOf(row) {
  const key = {
    d: row.overdue.days,
    a: row.overdue.amountPaise,
    u: row.upcoming.nextDueOn,
    n: nameOf(row),
    i: row.loan.id,
  };
  return Buffer.from(JSON.stringify(key)).toString('base64url');
}

/** A stand-in row from a cursor, to compare real rows against. */
function rowFromCursor(cursor) {
  try {
    const k = JSON.parse(Buffer.from(cursor, 'base64url').toString('utf8'));
    if (typeof k.i !== 'string' || typeof k.n !== 'string') throw new Error('bad');
    return {
      overdue: { days: Number(k.d) || 0, amountPaise: Number(k.a) || 0 },
      upcoming: { nextDueOn: typeof k.u === 'string' ? k.u : '' },
      loan: { id: k.i, borrower: { name: k.n } },
    };
  } catch {
    throw ApiError.badRequest('This list link is not valid. Pull down to load the list again.');
  }
}

function matches(row, search) {
  if (!search) return true;
  const q = search.toLowerCase();
  const b = row.loan.borrower ?? {};
  if ([b.name, b.mobile, row.loan.loanNumber].some((v) => v && v.toLowerCase().includes(q))) return true;
  // Vehicle / chassis number, any spacing or case ("up 32-ab" finds "UP 32 AB 1234").
  const key = cleanNumber(search);
  const a = row.loan.asset ?? {};
  return key.length >= 2 && [a.vehicleNumber, a.chassisNumber].some((v) => v && cleanNumber(v).includes(key));
}

function toItem(row) {
  return {
    loan: row.loan,
    overdue: { amount: toRupees(row.overdue.amountPaise), count: row.overdue.count, days: row.overdue.days },
    dueToday: { amount: toRupees(row.dueToday.amountPaise), count: row.dueToday.count },
    upcoming: {
      amount: toRupees(row.upcoming.amountPaise),
      count: row.upcoming.count,
      nextDueOn: row.upcoming.nextDueOn,
    },
    charges: toRupees(row.chargesPaise),
    penalty: toRupees(row.penaltyPaise),
    collectNow: toRupees(row.collectNowPaise),
  };
}

/**
 * Ledger money of one type dated `from` … `to` (inclusive). Payments that were undone are left
 * out; `excludeLoanIds` leaves out entries of some loans (e.g. cancelled ones).
 */
async function ledgerTotal(ownerId, type, from, to, { excludeLoanIds = [] } = {}) {
  const [row] = await Transaction.aggregate([
    {
      $match: {
        ownerId: new mongoose.Types.ObjectId(String(ownerId)),
        type,
        date: { $gte: parseDate(from), $lte: parseDate(to) },
        reversedAt: null,
        ...(excludeLoanIds.length ? { loanId: { $nin: excludeLoanIds } } : {}),
      },
    },
    { $group: { _id: null, amountPaise: { $sum: '$amountPaise' }, count: { $sum: 1 } } },
  ]);
  return { amount: toRupees(row?.amountPaise ?? 0), count: row?.count ?? 0 };
}

/** Payments taken on `day` (undone ones left out). */
const collectedOn = (ownerId, day) =>
  ledgerTotal(ownerId, Transaction.TRANSACTION_TYPE.PAYMENT, day, day);

/** Every open loan of the owner, as collection rows on `today` (coming up to `until`). */
/**
 * `opts.loanFilter`: extra conditions on the loans (reports: one dealer).
 * `opts.withAddress`: also load the borrower's address (reports show it short).
 */
async function openLoanRows(ownerId, today, until, { loanFilter = {}, withAddress = false } = {}) {
  const loans = await Loan.find({ ownerId, status: LOAN_STATUS.ACTIVE, ...loanFilter })
    .populate('borrowerId', withAddress ? 'name mobile address' : 'name mobile')
    .lean();
  return loans.map((loan) => collectionRow(loan, today, until));
}

/** { count, amount } of the rows in one view. */
function viewTotal(rows, view) {
  const amountOf = {
    [VIEW.TODAY]: (r) => r.dueToday.amountPaise,
    [VIEW.OVERDUE]: (r) => r.overdue.amountPaise,
    [VIEW.UPCOMING]: (r) => r.upcoming.amountPaise,
  }[view];
  const list = rows.filter((r) => inView(r, view));
  return { count: list.length, amount: toRupees(list.reduce((t, r) => t + amountOf(r), 0)) };
}

/**
 * GET /collections?view=today|overdue|upcoming&days=7&search=
 * The summary counts every open loan (search does not change it); items are the chosen view.
 */
async function listCollections(ownerId, { view, days, search, limit = 30, cursor }) {
  const today = todayInIndia();
  const until = addDays(today, days);
  const rows = await openLoanRows(ownerId, today, until);

  const sort = SORT[view];
  const matching = rows.filter((r) => inView(r, view) && matches(r, search)).sort(sort);
  const after = cursor ? rowFromCursor(cursor) : null;
  const rest = after ? matching.filter((r) => sort(r, after) > 0) : matching;
  const page = rest.slice(0, limit);
  const hasMore = rest.length > limit;

  return {
    asOf: today,
    view,
    days,
    upcomingTill: until,
    summary: {
      today: viewTotal(rows, VIEW.TODAY),
      overdue: viewTotal(rows, VIEW.OVERDUE),
      upcoming: viewTotal(rows, VIEW.UPCOMING),
      collectedToday: await collectedOn(ownerId, today),
    },
    total: matching.length, // loans in this view after search, on all pages
    items: page.map(toItem),
    nextCursor: hasMore ? cursorOf(page[page.length - 1]) : null,
  };
}

module.exports = {
  VIEW,
  listCollections,
  collectionRow,
  openLoanRows,
  viewTotal,
  ledgerTotal,
  collectedOn,
};
