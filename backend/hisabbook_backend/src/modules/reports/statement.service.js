/**
 * Report rows for the PDFs (tracker step 11). One lender's data only; cancelled loans never
 * appear (edge case 30); undone payments are left out. Amounts in rupees, dates "YYYY-MM-DD".
 *
 *  - expected:   every kisht (and byaj month) due from … to: due, paid, left — on loans that are
 *                open or closed (closed ones show as paid).
 *  - collection: payments received from … to, with where each went.
 *  - lent:       loans given from … to: amount, charges / upfront interest kept, money handed over.
 *  - overdue:    open loans late today: days late, late amount, balance. With from / to (owner,
 *                18 Dec 2026): only the late EMIs due in the range.
 *  - interest / penalty: per customer. With from / to: only the EMIs (byaj: months) due in the
 *                range. No from / to = all time, as before.
 */
const mongoose = require('mongoose');
const Loan = require('../loans/loan.model');
const Transaction = require('../transactions/transaction.model');
const { LOAN_STATUS } = require('../../constants/loan_status');
const { todayInIndia } = require('../loans/loan.validation');
const { effectiveKishte, byajTerms, byajPenaltyInRange } = require('../loans/loan.penalty');
const { byajOwedPaise, formatDate, kishtDuePaise, penaltyTotals, toLoanResponse } = require('../loans/loan.service');
const { LOAN_KIND, addDays, byajDueDates, byajAccruedPaise, daysBetween } = require('../loans/engine');
const { openLoanRows } = require('../collections/collection.service');
const { dealerCondition } = require('../loans/loan.dealer');
const { shortAddress } = require('../../utils/address');

/**
 * What a loan was for and its vehicle number, for report rows (owner, 11 Dec 2026). Works on a
 * saved loan or a loan answer; older loans give nulls.
 */
const assetCols = (loan) => ({
  purpose: loan?.purpose ?? null,
  purposeOther: loan?.purposeOther ?? null,
  vehicleNumber: loan?.asset?.vehicleNumber ?? null,
  // Owner, 16 Dec 2026: dealer (null = the lender's own loan) and the borrower's short address.
  assignedTo: loan?.assignedTo || null,
  address: addressOf(loan),
});

/** Short address from a saved loan (populated borrowerId) or a loan answer (borrower.address). */
function addressOf(loan) {
  if (!loan) return '';
  if (typeof loan.borrower?.address === 'string') return loan.borrower.address;
  return shortAddress(loan.borrowerId?.address);
}

/** Mongo conditions for one dealer's loans, or none. */
const loanFilterOf = (assignedTo) => (assignedTo ? dealerCondition(assignedTo) : {});

const TYPE = Object.freeze({
  EXPECTED: 'expected',
  COLLECTION: 'collection',
  LENT: 'lent',
  OVERDUE: 'overdue',
  // Client requirements R2 / R3 (7 Dec 2026): per customer, total / paid / waived / left.
  INTEREST: 'interest',
  PENALTY: 'penalty',
});

/** Expected repayments: which EMIs (owner, 18 Dec 2026). Part-paid counts as unpaid. */
const SHOW = Object.freeze({ ALL: 'all', PAID: 'paid', UNPAID: 'unpaid' });

/** Reports with no date range (as of today). */
const AS_OF_TODAY = new Set([TYPE.OVERDUE, TYPE.INTEREST, TYPE.PENALTY]);

const toRupees = (paise) => paise / 100;
const ymdDate = (ymd) => new Date(`${ymd}T00:00:00Z`);
const borrowerName = (loan) => loan.borrowerId?.name ?? '';
const borrowerMobile = (loan) => loan.borrowerId?.mobile ?? '';
const kindOf = (loan) => loan.kind ?? LOAN_KIND.BYAJ;

function sum(rows, field) {
  return toRupees(rows.reduce((t, r) => t + Math.round(r[field] * 100), 0));
}

async function expectedRows(ownerId, from, to, today, loanFilter, show = SHOW.ALL) {
  const loans = await Loan.find({ ownerId, status: { $ne: LOAN_STATUS.CANCELLED }, ...loanFilter })
    .populate('borrowerId', 'name mobile address')
    .lean();
  let rows = [];
  for (const loan of loans) {
    const base = {
      loanId: String(loan._id),
      loanNumber: loan.loanNumber ?? '',
      borrower: borrowerName(loan),
      mobile: borrowerMobile(loan),
      kind: kindOf(loan),
      ...assetCols(loan),
    };
    if (base.kind === LOAN_KIND.BYAJ) {
      const terms = byajTerms(loan);
      const dues = byajDueDates(terms.startOn, to);
      dues.forEach((d, i) => {
        if (d < from) return;
        const prev = i === 0 ? terms.startOn : dues[i - 1];
        const duePaise = byajAccruedPaise(terms, d) - byajAccruedPaise(terms, prev);
        const leftPaise = loan.status === LOAN_STATUS.ACTIVE
          ? Math.max(0, Math.min(duePaise, byajOwedPaise(loan, d)))
          : 0;
        rows.push({ ...base, dueOn: d, kishtNo: null, due: toRupees(duePaise),
          paid: toRupees(duePaise - leftPaise), left: toRupees(leftPaise) });
      });
      continue;
    }
    for (const k of effectiveKishte(loan, today)) {
      const on = formatDate(k.dueOn);
      if (on < from || on > to) continue;
      // Kisht only (interest + principal); penalty has its own report (owner, 6 Dec 2026).
      const leftPaise = loan.status === LOAN_STATUS.ACTIVE ? Math.max(0, kishtDuePaise(k)) : 0;
      const duePaise = k.totalPaise - (k.interestWaivedPaise ?? 0);
      rows.push({ ...base, dueOn: on, kishtNo: k.no, due: toRupees(duePaise),
        paid: toRupees(Math.max(0, duePaise - leftPaise)), left: toRupees(leftPaise) });
    }
  }
  rows.sort((a, b) => a.dueOn.localeCompare(b.dueOn) || a.borrower.localeCompare(b.borrower)
    || (a.kishtNo ?? 0) - (b.kishtNo ?? 0));
  if (show !== SHOW.ALL) {
    const wantLeft = show === SHOW.UNPAID;
    rows = rows.filter((r) => (r.left > 0) === wantLeft);
  }
  return { rows, totals: { due: sum(rows, 'due'), paid: sum(rows, 'paid'), left: sum(rows, 'left') } };
}

async function collectionRows(ownerId, from, to, loanFilter) {
  const loanIds = Object.keys(loanFilter).length
    ? await Loan.find({ ownerId, ...loanFilter }).distinct('_id')
    : null;
  const payments = await Transaction.find({
    ownerId,
    ...(loanIds ? { loanId: { $in: loanIds } } : {}),
    type: Transaction.TRANSACTION_TYPE.PAYMENT,
    reversedAt: null,
    date: { $gte: ymdDate(from), $lte: ymdDate(to) },
  })
    .sort({ date: 1, _id: 1 })
    .populate('borrowerId', 'name mobile address')
    .populate('loanId', 'loanNumber kind purpose purposeOther asset assignedTo')
    .lean();
  const rows = payments.map((p) => {
    const a = p.allocation ?? {};
    return {
      date: formatDate(p.date),
      loanNumber: p.loanId?.loanNumber ?? '',
      borrower: p.borrowerId?.name ?? '',
      mobile: p.borrowerId?.mobile ?? '',
      ...assetCols(p.loanId),
      address: shortAddress(p.borrowerId?.address),
      mode: p.mode ?? 'cash',
      amount: toRupees(p.amountPaise),
      principal: toRupees(a.principalPaise ?? 0),
      interest: toRupees(a.interestPaise ?? 0),
      penalty: toRupees(a.penaltyPaise ?? 0),
      charges: toRupees(a.chargesPaise ?? 0),
      discount: toRupees(a.discountPaise ?? 0),
    };
  });
  const totals = Object.fromEntries(
    ['amount', 'principal', 'interest', 'penalty', 'charges', 'discount'].map((f) => [f, sum(rows, f)]),
  );
  const byMode = {};
  for (const r of rows) byMode[r.mode] = toRupees(Math.round((byMode[r.mode] ?? 0) * 100) + Math.round(r.amount * 100));
  return { rows, totals: { ...totals, count: rows.length, byMode } };
}

async function lentRows(ownerId, from, to, loanFilter) {
  const loans = await Loan.find({
    ownerId,
    ...loanFilter,
    status: { $ne: LOAN_STATUS.CANCELLED },
    startDate: { $gte: ymdDate(from), $lte: ymdDate(to) },
  })
    .sort({ startDate: 1, _id: 1 })
    .populate('borrowerId', 'name mobile address')
    .lean();
  const rows = loans.map((l) => {
    const upfront = l.upfrontInterestPaise ?? 0;
    const payout = l.payoutPaise ?? l.principalPaise;
    return {
      date: formatDate(l.startDate),
      loanNumber: l.loanNumber ?? '',
      borrower: borrowerName(l),
      mobile: borrowerMobile(l),
      kind: kindOf(l),
      status: l.status,
      ...assetCols(l),
      principal: toRupees(l.principalPaise),
      charges: toRupees(Math.max(0, l.principalPaise - payout - upfront)),
      upfrontInterest: toRupees(upfront),
      payout: toRupees(payout),
    };
  });
  const totals = Object.fromEntries(
    ['principal', 'charges', 'upfrontInterest', 'payout'].map((f) => [f, sum(rows, f)]),
  );
  return { rows, totals: { ...totals, count: rows.length } };
}

async function overdueRows(ownerId, today, loanFilter, range) {
  if (range) return overdueInRange(ownerId, today, loanFilter, range);
  const rows = (await openLoanRows(ownerId, today, today, { loanFilter, withAddress: true }))
    .filter((r) => r.loan.daysOverdue > 0)
    .sort((a, b) => b.loan.daysOverdue - a.loan.daysOverdue)
    .map((r) => ({
      loanNumber: r.loan.loanNumber ?? '',
      borrower: r.loan.borrower?.name ?? '',
      mobile: r.loan.borrower?.mobile ?? '',
      kind: r.loan.kind,
      ...assetCols(r.loan),
      lateSince: r.loan.daysOverdue ? formatDate(new Date(ymdDate(today).getTime() - r.loan.daysOverdue * 86400000)) : null,
      days: r.loan.daysOverdue,
      lateCount: r.overdue.count,
      overdue: toRupees(r.overdue.amountPaise),
      balance: r.loan.totalOutstanding,
    }));
  return { rows, totals: { count: rows.length, overdue: sum(rows, 'overdue'), balance: sum(rows, 'balance') } };
}

/**
 * Overdue with dates (owner, 18 Dec 2026, D1): open loans with EMIs (byaj: months) due from …
 * to that are late today and not fully paid. Late amount, count and "late since" are of those
 * EMIs only; balance is the loan's whole balance. A due date of today is not late yet.
 */
async function overdueInRange(ownerId, today, loanFilter, { from, to }) {
  const until = to < today ? to : addDays(today, -1);
  if (from > until) return { rows: [], totals: { count: 0, overdue: 0, balance: 0 } };
  const active = { ...loanFilter, status: LOAN_STATUS.ACTIVE };
  const [{ rows: dues }, open] = await Promise.all([
    expectedRows(ownerId, from, until, today, active, SHOW.UNPAID),
    openLoanRows(ownerId, today, today, { loanFilter, withAddress: true }),
  ]);
  const late = new Map();
  for (const d of dues) {
    const l = late.get(d.loanId) ?? { count: 0, paise: 0, oldest: d.dueOn };
    l.count += 1;
    l.paise += Math.round(d.left * 100);
    if (d.dueOn < l.oldest) l.oldest = d.dueOn;
    late.set(d.loanId, l);
  }
  const rows = open
    .filter((r) => late.has(r.loan.id))
    .map((r) => {
      const l = late.get(r.loan.id);
      return {
        loanNumber: r.loan.loanNumber ?? '',
        borrower: r.loan.borrower?.name ?? '',
        mobile: r.loan.borrower?.mobile ?? '',
        kind: r.loan.kind,
        ...assetCols(r.loan),
        lateSince: l.oldest,
        days: daysBetween(l.oldest, today),
        lateCount: l.count,
        overdue: toRupees(l.paise),
        balance: r.loan.totalOutstanding,
      };
    })
    .sort((a, b) => b.days - a.days || a.borrower.localeCompare(b.borrower));
  return { rows, totals: { count: rows.length, overdue: sum(rows, 'overdue'), balance: sum(rows, 'balance') } };
}

/**
 * Interest or penalty of one loan for EMIs (byaj: months) due from … to (owner, 18 Dec 2026, D2),
 * in rupees. EMI loans: interest taken at the loan date counts on the loan date.
 */
function amountsInRange(loan, today, which, { from, to }) {
  const active = loan.status === LOAN_STATUS.ACTIVE;
  const r = (p) => ({ total: toRupees(p.totalPaise), paid: toRupees(p.paidPaise),
    waived: toRupees(p.waivedPaise), left: toRupees(p.leftPaise) });
  const inRange = (on) => on >= from && on <= to;
  if (kindOf(loan) === LOAN_KIND.BYAJ) {
    if (which === TYPE.PENALTY) {
      return r(active ? byajPenaltyInRange(loan, today, from, to) : { totalPaise: 0, paidPaise: 0, waivedPaise: 0, leftPaise: 0 });
    }
    const terms = byajTerms(loan);
    const dues = byajDueDates(terms.startOn, to);
    const t = { totalPaise: 0, paidPaise: 0, waivedPaise: 0, leftPaise: 0 };
    dues.forEach((d, i) => {
      if (d < from) return;
      const prev = i === 0 ? terms.startOn : dues[i - 1];
      const monthPaise = byajAccruedPaise(terms, d) - byajAccruedPaise(terms, prev);
      const left = active ? Math.max(0, Math.min(monthPaise, byajOwedPaise(loan, d))) : 0;
      t.totalPaise += monthPaise;
      t.paidPaise += monthPaise - left;
      t.leftPaise += left;
    });
    return r(t);
  }
  const kishte = effectiveKishte(loan, today).filter((k) => inRange(formatDate(k.dueOn)));
  if (which === TYPE.PENALTY) return r(penaltyTotals(kishte));
  const t = { totalPaise: 0, paidPaise: 0, waivedPaise: 0, leftPaise: 0 };
  for (const k of kishte) {
    t.totalPaise += k.interestPaise ?? 0;
    t.paidPaise += k.interestPaidPaise ?? 0;
    t.waivedPaise += k.interestWaivedPaise ?? 0;
  }
  const upfront = loan.upfrontInterestPaise ?? 0;
  if (upfront && inRange(formatDate(loan.startDate))) {
    t.totalPaise += upfront;
    t.paidPaise += upfront;
  }
  t.leftPaise = Math.max(0, t.totalPaise - t.paidPaise - t.waivedPaise);
  return r(t);
}

/**
 * Interest or penalty of every loan, grouped by customer (name A–Z, then loan date), with a
 * subtotal per customer and a grand total. `scope`: 'open' (default) or 'all' (closed too);
 * cancelled loans never. Penalty report: only loans that ever had penalty.
 */
async function perCustomerRows(ownerId, today, which, scope, loanFilter, range) {
  const loans = await Loan.find({
    ownerId,
    ...loanFilter,
    status: scope === 'all' ? { $ne: LOAN_STATUS.CANCELLED } : LOAN_STATUS.ACTIVE,
  })
    .sort({ startDate: 1, _id: 1 })
    .populate('borrowerId', 'name mobile address')
    .lean();
  const rows = [];
  for (const loan of loans) {
    let amounts;
    if (range) {
      amounts = amountsInRange(loan, today, which, range);
      // With dates, a loan with nothing due in the range is not listed.
      if (amounts.total <= 0 && amounts.waived <= 0) continue;
    } else {
      const r = toLoanResponse(loan, ymdDate(today), { withInstallments: false });
      amounts = which === TYPE.INTEREST
        ? r.interestSummary
        : { total: r.penaltyTotal ?? 0, paid: r.penaltyPaid ?? 0, waived: r.penaltyWaived ?? 0, left: r.penaltyLeft ?? 0 };
      if (which === TYPE.PENALTY && amounts.total <= 0 && amounts.waived <= 0) continue;
    }
    rows.push({
      borrowerId: loan.borrowerId?._id?.toString() ?? '',
      borrower: borrowerName(loan),
      mobile: borrowerMobile(loan),
      loanNumber: loan.loanNumber ?? '',
      kind: kindOf(loan),
      status: loan.status,
      ...assetCols(loan),
      givenOn: formatDate(loan.startDate),
      total: amounts.total,
      paid: amounts.paid,
      waived: amounts.waived,
      left: amounts.left,
    });
  }
  rows.sort((a, b) => a.borrower.toLowerCase().localeCompare(b.borrower.toLowerCase())
    || a.borrowerId.localeCompare(b.borrowerId) || a.givenOn.localeCompare(b.givenOn));
  const customers = [];
  for (const r of rows) {
    let c = customers.at(-1);
    if (!c || c.borrowerId !== r.borrowerId) {
      c = { borrowerId: r.borrowerId, borrower: r.borrower, mobile: r.mobile, loans: 0, total: 0, paid: 0, waived: 0, left: 0 };
      customers.push(c);
    }
    c.loans += 1;
    for (const f of ['total', 'paid', 'waived', 'left']) c[f] = toRupees(Math.round(c[f] * 100) + Math.round(r[f] * 100));
  }
  return {
    rows,
    customers,
    totals: {
      customers: customers.length,
      loans: rows.length,
      total: sum(rows, 'total'),
      paid: sum(rows, 'paid'),
      waived: sum(rows, 'waived'),
      left: sum(rows, 'left'),
    },
  };
}

/**
 * GET /reports/statement?type=&from=&to=&scope=&assignedTo=&show=
 * `onlyLoans`: extra Mongo conditions on the loans (an employee's own borrowers).
 */
async function getStatement(ownerId, { type, from, to, scope = 'open', assignedTo, show = SHOW.ALL }, onlyLoans = {}) {
  const today = todayInIndia();
  const f = { ...loanFilterOf(assignedTo), ...onlyLoans };
  // Overdue / interest / penalty: dates are optional (none = all time, D3).
  const range = from && to ? { from, to } : null;
  const data = {
    [TYPE.EXPECTED]: () => expectedRows(ownerId, from, to, today, f, show),
    [TYPE.COLLECTION]: () => collectionRows(ownerId, from, to, f),
    [TYPE.LENT]: () => lentRows(ownerId, from, to, f),
    [TYPE.OVERDUE]: () => overdueRows(ownerId, today, f, range),
    [TYPE.INTEREST]: () => perCustomerRows(ownerId, today, TYPE.INTEREST, scope, f, range),
    [TYPE.PENALTY]: () => perCustomerRows(ownerId, today, TYPE.PENALTY, scope, f, range),
  }[type];
  const { rows, totals, customers } = await data();
  return {
    type,
    asOf: today,
    from: range?.from ?? null,
    to: range?.to ?? null,
    ...(customers ? { scope, customers } : {}),
    assignedTo: assignedTo ?? null,
    ...(type === TYPE.EXPECTED ? { show } : {}),
    rows,
    totals,
  };
}

module.exports = { TYPE, SHOW, AS_OF_TODAY, getStatement, loanFilterOf };
