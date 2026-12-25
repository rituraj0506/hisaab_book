/**
 * Collections by date (client requirement #2, 11 Dec 2026; tracker COLLECTIONS_DATE_WISE_TRACKER.md).
 *
 * GET /collections/dues?mode=collect|overdue&from&to&search&limit&cursor
 *  - collect: kishte due on the chosen date(s) that still have something left to collect
 *    (default: today). Any date — past, today or future — a month or a range.
 *  - overdue: kishte due on the chosen date(s) that are still unpaid today, i.e. due before today
 *    (default: every late kisht up to yesterday).
 * One item per loan (its kishte in the dates, the amount left), a total for all pages, search
 * (name, mobile, loan no., vehicle / chassis no.) and paging. Kisht only — penalty is apart, as on
 * every other screen (owner, 6 Dec 2026). The old GET /collections is unchanged.
 */
const Loan = require('../loans/loan.model');
const ApiError = require('../../utils/ApiError');
const { LOAN_STATUS } = require('../../constants/loan_status');
const { todayInIndia } = require('../loans/loan.validation');
const { effectiveKishte, byajTerms } = require('../loans/loan.penalty');
const { byajOwedPaise, formatDate, kishtDuePaise, toLoanResponse } = require('../loans/loan.service');
const { LOAN_KIND, byajDueDates, byajAccruedPaise, addDays, daysBetween } = require('../loans/engine');
const { cleanNumber } = require('../loans/loan.asset');

const MODE = Object.freeze({ COLLECT: 'collect', OVERDUE: 'overdue' });
const toRupees = (paise) => paise / 100;
const kindOf = (loan) => loan.kind ?? LOAN_KIND.BYAJ;

/** The kishte (or byaj months) of one loan falling due from..to with something left today. */
function duesOf(loan, from, to, today) {
  const out = [];
  if (kindOf(loan) === LOAN_KIND.BYAJ) {
    const terms = byajTerms(loan);
    const dates = byajDueDates(terms.startOn, to);
    dates.forEach((d, i) => {
      if ((from && d < from) || d > to) return;
      const prev = i === 0 ? terms.startOn : dates[i - 1];
      const duePaise = byajAccruedPaise(terms, d) - byajAccruedPaise(terms, prev);
      const leftPaise = Math.max(0, Math.min(duePaise, byajOwedPaise(loan, today)));
      if (leftPaise > 0) out.push({ no: null, dueOn: d, leftPaise });
    });
    return out;
  }
  for (const k of effectiveKishte(loan, today)) {
    const on = formatDate(k.dueOn);
    if ((from && on < from) || on > to) continue;
    const leftPaise = Math.max(0, kishtDuePaise(k));
    if (leftPaise > 0) out.push({ no: k.no, dueOn: on, leftPaise });
  }
  return out;
}

const nameOf = (item) => (item.loan.borrower?.name ?? '').toLowerCase();

const SORT = {
  // Soonest first, then name.
  [MODE.COLLECT]: (a, b) =>
    a.firstDueOn.localeCompare(b.firstDueOn) || nameOf(a).localeCompare(nameOf(b)) || a.loan.id.localeCompare(b.loan.id),
  // Most days late first, then the biggest amount.
  [MODE.OVERDUE]: (a, b) =>
    b.daysLate - a.daysLate || b.amountPaise - a.amountPaise || nameOf(a).localeCompare(nameOf(b))
    || a.loan.id.localeCompare(b.loan.id),
};

const cursorOf = (item) => Buffer.from(JSON.stringify({
  f: item.firstDueOn, d: item.daysLate, a: item.amountPaise, n: nameOf(item), i: item.loan.id,
})).toString('base64url');

function itemFromCursor(cursor) {
  try {
    const k = JSON.parse(Buffer.from(cursor, 'base64url').toString('utf8'));
    if (typeof k.i !== 'string' || typeof k.f !== 'string') throw new Error('bad');
    return {
      firstDueOn: k.f,
      daysLate: Number(k.d) || 0,
      amountPaise: Number(k.a) || 0,
      loan: { id: k.i, borrower: { name: String(k.n ?? '') } },
    };
  } catch {
    throw ApiError.badRequest('This list link is not valid. Pull down to load the list again.');
  }
}

function matches(item, search) {
  if (!search) return true;
  const q = search.toLowerCase();
  const l = item.loan;
  if ([l.borrower?.name, l.borrower?.mobile, l.loanNumber].some((v) => v && v.toLowerCase().includes(q))) return true;
  const key = cleanNumber(search);
  return key.length >= 2
    && [l.asset?.vehicleNumber, l.asset?.chassisNumber].some((v) => v && cleanNumber(v).includes(key));
}

/** The dates actually used (defaults filled in; overdue never reaches today). */
function window(mode, from, to, today) {
  const yesterday = addDays(today, -1);
  if (mode === MODE.OVERDUE) {
    const end = !to || to > yesterday ? yesterday : to;
    return { from: from ?? null, to: end };
  }
  const start = from ?? today;
  return { from: start, to: to ?? start };
}

async function listDues(ownerId, { mode = MODE.COLLECT, from, to, search, limit = 30, cursor }) {
  const today = todayInIndia();
  const w = window(mode, from, to, today);
  const empty = w.from && w.to < w.from; // e.g. overdue for today only: nothing can be late yet

  const loans = empty
    ? []
    : await Loan.find({ ownerId, status: LOAN_STATUS.ACTIVE }).populate('borrowerId', 'name mobile').lean();
  const asOf = new Date(`${today}T00:00:00Z`);
  const all = [];
  for (const loan of loans) {
    const dues = duesOf(loan, w.from, w.to, today);
    if (!dues.length) continue;
    const amountPaise = dues.reduce((t, d) => t + d.leftPaise, 0);
    const firstDueOn = dues[0].dueOn;
    all.push({
      loan: toLoanResponse(loan, asOf, { withInstallments: false }),
      kishte: dues.map((d) => ({ no: d.no, dueOn: d.dueOn, left: toRupees(d.leftPaise), late: d.dueOn < today })),
      firstDueOn,
      lastDueOn: dues[dues.length - 1].dueOn,
      daysLate: firstDueOn < today ? daysBetween(firstDueOn, today) : 0,
      amountPaise,
    });
  }

  const matching = all.filter((i) => matches(i, search)).sort(SORT[mode]);
  const after = cursor ? itemFromCursor(cursor) : null;
  const rest = after ? matching.filter((i) => SORT[mode](i, after) > 0) : matching;
  const page = rest.slice(0, limit);
  const totalPaise = matching.reduce((t, i) => t + i.amountPaise, 0);

  return {
    asOf: today,
    mode,
    from: w.from,
    to: w.to,
    // For all pages (after search): loans, kishte, amount still to collect / late.
    total: {
      loans: matching.length,
      kishte: matching.reduce((t, i) => t + i.kishte.length, 0),
      amount: toRupees(totalPaise),
    },
    items: page.map(({ amountPaise, ...i }) => ({ ...i, amount: toRupees(amountPaise) })),
    nextCursor: rest.length > limit ? cursorOf(page[page.length - 1]) : null,
  };
}

module.exports = { MODE, listDues, duesOf };
