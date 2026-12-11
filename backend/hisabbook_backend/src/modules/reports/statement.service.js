/**
 * Report rows for the PDFs (tracker step 11). One lender's data only; cancelled loans never
 * appear (edge case 30); undone payments are left out. Amounts in rupees, dates "YYYY-MM-DD".
 *
 *  - expected:   every kisht (and byaj month) due from … to: due, paid, left — on loans that are
 *                open or closed (closed ones show as paid).
 *  - collection: payments received from … to, with where each went.
 *  - lent:       loans given from … to: amount, charges / upfront interest kept, money handed over.
 *  - overdue:    open loans late today (from / to not used): days late, late amount, balance.
 */
const mongoose = require('mongoose');
const Loan = require('../loans/loan.model');
const Transaction = require('../transactions/transaction.model');
const { LOAN_STATUS } = require('../../constants/loan_status');
const { todayInIndia } = require('../loans/loan.validation');
const { effectiveKishte, byajTerms } = require('../loans/loan.penalty');
const { byajOwedPaise, formatDate, kishtDuePaise, toLoanResponse } = require('../loans/loan.service');
const { LOAN_KIND, byajDueDates, byajAccruedPaise } = require('../loans/engine');
const { openLoanRows } = require('../collections/collection.service');

/**
 * What a loan was for and its vehicle number, for report rows (owner, 11 Dec 2026). Works on a
 * saved loan or a loan answer; older loans give nulls.
 */
const assetCols = (loan) => ({
  purpose: loan?.purpose ?? null,
  purposeOther: loan?.purposeOther ?? null,
  vehicleNumber: loan?.asset?.vehicleNumber ?? null,
});

const TYPE = Object.freeze({
  EXPECTED: 'expected',
  COLLECTION: 'collection',
  LENT: 'lent',
  OVERDUE: 'overdue',
  // Client requirements R2 / R3 (7 Dec 2026): per customer, total / paid / waived / left.
  INTEREST: 'interest',
  PENALTY: 'penalty',
});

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

async function expectedRows(ownerId, from, to, today) {
  const loans = await Loan.find({ ownerId, status: { $ne: LOAN_STATUS.CANCELLED } })
    .populate('borrowerId', 'name mobile')
    .lean();
  const rows = [];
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
  return { rows, totals: { due: sum(rows, 'due'), paid: sum(rows, 'paid'), left: sum(rows, 'left') } };
}

async function collectionRows(ownerId, from, to) {
  const payments = await Transaction.find({
    ownerId,
    type: Transaction.TRANSACTION_TYPE.PAYMENT,
    reversedAt: null,
    date: { $gte: ymdDate(from), $lte: ymdDate(to) },
  })
    .sort({ date: 1, _id: 1 })
    .populate('borrowerId', 'name mobile')
    .populate('loanId', 'loanNumber kind purpose purposeOther asset')
    .lean();
  const rows = payments.map((p) => {
    const a = p.allocation ?? {};
    return {
      date: formatDate(p.date),
      loanNumber: p.loanId?.loanNumber ?? '',
      borrower: p.borrowerId?.name ?? '',
      mobile: p.borrowerId?.mobile ?? '',
      ...assetCols(p.loanId),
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

async function lentRows(ownerId, from, to) {
  const loans = await Loan.find({
    ownerId,
    status: { $ne: LOAN_STATUS.CANCELLED },
    startDate: { $gte: ymdDate(from), $lte: ymdDate(to) },
  })
    .sort({ startDate: 1, _id: 1 })
    .populate('borrowerId', 'name mobile')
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

async function overdueRows(ownerId, today) {
  const rows = (await openLoanRows(ownerId, today, today))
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
 * Interest or penalty of every loan, grouped by customer (name A–Z, then loan date), with a
 * subtotal per customer and a grand total. `scope`: 'open' (default) or 'all' (closed too);
 * cancelled loans never. Penalty report: only loans that ever had penalty.
 */
async function perCustomerRows(ownerId, today, which, scope) {
  const loans = await Loan.find({
    ownerId,
    status: scope === 'all' ? { $ne: LOAN_STATUS.CANCELLED } : LOAN_STATUS.ACTIVE,
  })
    .sort({ startDate: 1, _id: 1 })
    .populate('borrowerId', 'name mobile')
    .lean();
  const rows = [];
  for (const loan of loans) {
    const r = toLoanResponse(loan, ymdDate(today), { withInstallments: false });
    const amounts = which === TYPE.INTEREST
      ? r.interestSummary
      : { total: r.penaltyTotal ?? 0, paid: r.penaltyPaid ?? 0, waived: r.penaltyWaived ?? 0, left: r.penaltyLeft ?? 0 };
    if (which === TYPE.PENALTY && amounts.total <= 0 && amounts.waived <= 0) continue;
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

/** GET /reports/statement?type=&from=&to=&scope= */
async function getStatement(ownerId, { type, from, to, scope = 'open' }) {
  const today = todayInIndia();
  const data = {
    [TYPE.EXPECTED]: () => expectedRows(ownerId, from, to, today),
    [TYPE.COLLECTION]: () => collectionRows(ownerId, from, to),
    [TYPE.LENT]: () => lentRows(ownerId, from, to),
    [TYPE.OVERDUE]: () => overdueRows(ownerId, today),
    [TYPE.INTEREST]: () => perCustomerRows(ownerId, today, TYPE.INTEREST, scope),
    [TYPE.PENALTY]: () => perCustomerRows(ownerId, today, TYPE.PENALTY, scope),
  }[type];
  const { rows, totals, customers } = await data();
  return {
    type,
    asOf: today,
    from: AS_OF_TODAY.has(type) ? null : from,
    to: AS_OF_TODAY.has(type) ? null : to,
    ...(customers ? { scope, customers } : {}),
    rows,
    totals,
  };
}

module.exports = { TYPE, AS_OF_TODAY, getStatement };
