/**
 * Kamai (revenue / profit), tracker section 3.9 and decision P12: counted when the money comes
 * in (cash basis). Principal is never kamai. Kamai = interest + charges + penalty collected.
 *
 * Where it comes from:
 *  - payments in the ledger (not undone): their interest / byaj, charges and penalty parts,
 *    in the month of the payment date (edge cases 28, 29);
 *  - the loan date: charges cut from the payout and upfront interest (collected right then);
 *  - cancelled loans never count (edge case 30). A settle discount is not kamai (never received).
 *
 * "Expected" (current month only) = kamai so far this month + interest / byaj of kishte due
 * this month that is still unpaid.
 */
const mongoose = require('mongoose');
const Loan = require('../loans/loan.model');
const Transaction = require('../transactions/transaction.model');
const { LOAN_STATUS } = require('../../constants/loan_status');
const { todayInIndia } = require('../loans/loan.validation');
const { byajTerms } = require('../loans/loan.penalty');
const { byajOwedPaise, formatDate } = require('../loans/loan.service');
const { LOAN_KIND, byajDueDates, byajAccruedPaise } = require('../loans/engine');
const { dealerCondition } = require('../loans/loan.dealer');

/** Mongo conditions for one "Assigned to" (owner, 18 Dec 2026), or none (all loans). */
const loanFilterOf = (assignedTo) => (assignedTo ? dealerCondition(assignedTo) : {});

const PERIOD = Object.freeze({ MONTH: 'month', YEAR: 'year' });
/** Answer's period when from / to were given (owner, 18 Dec 2026): one bar per month in it. */
const RANGE = 'range';
const MONTH_NAMES = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

const toRupees = (paise) => paise / 100;
const emptyParts = () => ({ interestPaise: 0, chargesPaise: 0, penaltyPaise: 0 });
const lastDayOfMonth = (ym) => {
  const [y, m] = ym.split('-').map(Number);
  return `${ym}-${String(new Date(Date.UTC(y, m, 0)).getUTCDate()).padStart(2, '0')}`;
};

/** Map "YYYY-MM" -> parts collected from payments dated `from` … `to`. */
async function paymentKamaiByMonth(ownerId, from, to, loanFilter = {}) {
  // One dealer (or the own loans): only payments on those loans.
  const loanIds = Object.keys(loanFilter).length
    ? await Loan.find({ ownerId, ...loanFilter }).distinct('_id')
    : null;
  const rows = await Transaction.aggregate([
    {
      $match: {
        ownerId: new mongoose.Types.ObjectId(String(ownerId)),
        ...(loanIds ? { loanId: { $in: loanIds } } : {}),
        type: Transaction.TRANSACTION_TYPE.PAYMENT,
        reversedAt: null,
        date: { $gte: new Date(`${from}T00:00:00Z`), $lte: new Date(`${to}T00:00:00Z`) },
      },
    },
    {
      $group: {
        _id: { $dateToString: { format: '%Y-%m', date: '$date' } },
        interestPaise: { $sum: { $ifNull: ['$allocation.interestPaise', 0] } },
        chargesPaise: { $sum: { $ifNull: ['$allocation.chargesPaise', 0] } },
        penaltyPaise: { $sum: { $ifNull: ['$allocation.penaltyPaise', 0] } },
      },
    },
  ]);
  return new Map(rows.map((r) => [r._id, r]));
}

/** Loans (not cancelled) given `from` … `to`: what was kept back at payout, by month. */
async function payoutKamaiByMonth(ownerId, from, to, loanFilter = {}) {
  const loans = await Loan.find({
    ownerId,
    ...loanFilter,
    status: { $ne: LOAN_STATUS.CANCELLED },
    startDate: { $gte: new Date(`${from}T00:00:00Z`), $lte: new Date(`${to}T00:00:00Z`) },
  })
    .select('startDate principalPaise payoutPaise upfrontInterestPaise')
    .lean();
  const byMonth = new Map();
  for (const l of loans) {
    const upfront = l.upfrontInterestPaise ?? 0;
    const kept = l.principalPaise - (l.payoutPaise ?? l.principalPaise);
    const key = formatDate(l.startDate).slice(0, 7);
    const parts = byMonth.get(key) ?? emptyParts();
    parts.interestPaise += upfront;
    parts.chargesPaise += Math.max(0, kept - upfront);
    byMonth.set(key, parts);
  }
  return byMonth;
}

/** Interest / byaj of kishte due in `ym` that is still unpaid today (open loans). */
async function unpaidDueInMonth(ownerId, ym, loanFilter = {}) {
  const from = `${ym}-01`;
  const to = lastDayOfMonth(ym);
  const loans = await Loan.find({ ownerId, ...loanFilter, status: LOAN_STATUS.ACTIVE }).lean();
  let paise = 0;
  for (const loan of loans) {
    if ((loan.kind ?? LOAN_KIND.BYAJ) === LOAN_KIND.BYAJ) {
      const terms = byajTerms(loan);
      const dues = byajDueDates(terms.startOn, to);
      dues.forEach((d, i) => {
        if (d < from) return;
        const prev = i === 0 ? terms.startOn : dues[i - 1];
        const monthByaj = byajAccruedPaise(terms, d) - byajAccruedPaise(terms, prev);
        paise += Math.max(0, Math.min(monthByaj, byajOwedPaise(loan, d)));
      });
      continue;
    }
    for (const k of loan.installments ?? []) {
      const on = formatDate(k.dueOn);
      if (on < from || on > to) continue;
      paise += Math.max(
        0,
        k.interestPaise - (k.interestPaidPaise ?? 0) - (k.interestWaivedPaise ?? 0),
      );
    }
  }
  return paise;
}

function bar(key, label, from, to, parts, { today, expectedExtraPaise = null }) {
  const totalPaise = parts.interestPaise + parts.chargesPaise + parts.penaltyPaise;
  const current = from <= today && today <= to;
  return {
    key,
    label,
    from,
    to,
    current,
    future: from > today,
    interest: toRupees(parts.interestPaise),
    charges: toRupees(parts.chargesPaise),
    penalty: toRupees(parts.penaltyPaise),
    total: toRupees(totalPaise),
    // Only the bar holding today: what it would be if this month's kishte are all paid.
    expected: current && expectedExtraPaise !== null ? toRupees(totalPaise + expectedExtraPaise) : null,
  };
}

const add = (a, b) => ({
  interestPaise: a.interestPaise + (b?.interestPaise ?? 0),
  chargesPaise: a.chargesPaise + (b?.chargesPaise ?? 0),
  penaltyPaise: a.penaltyPaise + (b?.penaltyPaise ?? 0),
});

/** First year with a loan (not cancelled), or this year. */
async function firstYear(ownerId, thisYear) {
  const first = await Loan.findOne({ ownerId, status: { $ne: LOAN_STATUS.CANCELLED } })
    .sort({ startDate: 1 })
    .select('startDate')
    .lean();
  return first ? Math.min(thisYear, Number(formatDate(first.startDate).slice(0, 4))) : thisYear;
}

/**
 * GET /reports/kamai?period=month&year=2027 → 12 month bars of that year.
 * GET /reports/kamai?period=year → one bar per year, first loan year to this year.
 */
async function getKamai(ownerId, { period, year, from: rangeFrom, to: rangeTo, assignedTo }) {
  const f = loanFilterOf(assignedTo);
  const dealer = { assignedTo: assignedTo ?? null };
  const today = todayInIndia();
  const thisYear = Number(today.slice(0, 4));
  const startYear = await firstYear(ownerId, thisYear);
  if (rangeFrom && rangeTo) {
    return { ...(await kamaiInRange(ownerId, today, rangeFrom, rangeTo, { first: startYear, last: thisYear }, f)), ...dealer };
  }
  const fromYear = period === PERIOD.MONTH ? (year ?? thisYear) : startYear;
  const toYear = period === PERIOD.MONTH ? (year ?? thisYear) : thisYear;
  const from = `${fromYear}-01-01`;
  const to = `${toYear}-12-31`;

  const [payments, payouts] = await Promise.all([
    paymentKamaiByMonth(ownerId, from, to, f),
    payoutKamaiByMonth(ownerId, from, to, f),
  ]);
  const monthParts = (ym) => add(add(emptyParts(), payments.get(ym)), payouts.get(ym));
  const thisMonth = today.slice(0, 7);
  const extra = fromYear <= thisYear && thisYear <= toYear ? await unpaidDueInMonth(ownerId, thisMonth, f) : null;

  const bars = [];
  if (period === PERIOD.MONTH) {
    for (let m = 1; m <= 12; m += 1) {
      const ym = `${fromYear}-${String(m).padStart(2, '0')}`;
      bars.push(bar(ym, MONTH_NAMES[m - 1], `${ym}-01`, lastDayOfMonth(ym), monthParts(ym), {
        today,
        expectedExtraPaise: extra,
      }));
    }
  } else {
    for (let y = fromYear; y <= toYear; y += 1) {
      let parts = emptyParts();
      for (let m = 1; m <= 12; m += 1) parts = add(parts, monthParts(`${y}-${String(m).padStart(2, '0')}`));
      bars.push(bar(String(y), String(y), `${y}-01-01`, `${y}-12-31`, parts, { today, expectedExtraPaise: extra }));
    }
  }

  const sum = (field) => Math.round(bars.reduce((t, b) => t + b[field] * 100, 0)) / 100;
  return {
    asOf: today,
    period,
    year: period === PERIOD.MONTH ? fromYear : null,
    years: { first: startYear, last: thisYear },
    ...dealer,
    bars,
    total: { interest: sum('interest'), charges: sum('charges'), penalty: sum('penalty'), total: sum('total') },
  };
}

/**
 * GET /reports/kamai?from=&to=&assignedTo= (owner, 18 Dec 2026): one bar per month from … to; the first and
 * last bars are cut to the dates. "Expected" only on this month's bar when it is the whole month.
 */
async function kamaiInRange(ownerId, today, from, to, years, loanFilter) {
  const [payments, payouts] = await Promise.all([
    paymentKamaiByMonth(ownerId, from, to, loanFilter),
    payoutKamaiByMonth(ownerId, from, to, loanFilter),
  ]);
  const thisMonth = today.slice(0, 7);
  const bars = [];
  for (let ym = from.slice(0, 7); ym <= to.slice(0, 7);) {
    const start = `${ym}-01`;
    const end = lastDayOfMonth(ym);
    const barFrom = from > start ? from : start;
    const barTo = to < end ? to : end;
    const whole = barFrom === start && barTo === end;
    const extra = whole && ym === thisMonth ? await unpaidDueInMonth(ownerId, ym, loanFilter) : null;
    const parts = add(add(emptyParts(), payments.get(ym)), payouts.get(ym));
    bars.push(bar(ym, MONTH_NAMES[Number(ym.slice(5)) - 1], barFrom, barTo, parts, { today, expectedExtraPaise: extra }));
    const [y, m] = ym.split('-').map(Number);
    ym = m === 12 ? `${y + 1}-01` : `${y}-${String(m + 1).padStart(2, '0')}`;
  }
  const sum = (field) => Math.round(bars.reduce((t, b) => t + b[field] * 100, 0)) / 100;
  return {
    asOf: today,
    period: RANGE,
    year: null,
    from,
    to,
    years,
    bars,
    total: { interest: sum('interest'), charges: sum('charges'), penalty: sum('penalty'), total: sum('total') },
  };
}

module.exports = { PERIOD, getKamai };
