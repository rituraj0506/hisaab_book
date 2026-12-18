const ApiError = require('../../utils/ApiError');
const env = require('../../config/env');
const {
  LOAN_STATUS,
  INTEREST_TYPE,
  DAYS_PER_MONTH,
} = require('../../constants/loan_status');
const borrowerRepository = require('../borrowers/borrower.repository');
const loanRepository = require('./loan.repository');
const Transaction = require('../transactions/transaction.model');
const { sha256 } = require('../../utils/generate_id');
const Loan = require('./loan.model');
const { dealersUsed } = require('./loan.dealer');
const { shortAddress } = require('../../utils/address');
const {
  assetFieldsFromInput,
  assetResponse,
  assetHistoryResponse,
  numberWarnings,
  assetPatch,
} = require('./loan.asset');
const {
  effectiveKishte,
  kishtPenaltyLeftPaise,
  kishtPenaltyWaivedPaise,
  byajTerms,
  byajPenalty,
} = require('./loan.penalty');
const { todayInIndia, indiaDate } = require('./loan.validation');
const {
  LOAN_KIND,
  INTEREST_MODE,
  METHOD,
  byajInterestPaise,
  buildSchedule,
  computePayout,
  addMonths,
  monthsAndDays,
  byajAccruedPaise,
  byajLate,
} = require('./engine');

const MS_PER_DAY = 24 * 60 * 60 * 1000;
const MAX_NUMBER_ATTEMPTS = 25;

// ---------------------------------------------------------------------------
// Money and interest maths (pure functions, no database).
// ---------------------------------------------------------------------------

const rupeesToPaise = (rupees) => Math.round(rupees * 100);
const paiseToRupees = (paise) => paise / 100;
const percentToBps = (percent) => Math.round(percent * 100);

/** "2026-11-01" -> Date at UTC midnight. */
const parseDate = (yyyyMmDd) => new Date(`${yyyyMmDd}T00:00:00Z`);
const formatDate = (date) => date.toISOString().slice(0, 10);

/** Whole days from one date to another (0 if `to` is not after `from`). */
function daysBetween(from, to) {
  return Math.max(0, Math.round((to.getTime() - from.getTime()) / MS_PER_DAY));
}

const interestPaise = byajInterestPaise; // same rule, kept in the loan maths engine

const kindOf = (loan) => loan.kind ?? LOAN_KIND.BYAJ;

/** Byaj owed (counted − paid) on `ymd`. */
function byajOwedPaise(loan, ymd) {
  return Math.max(
    0,
    byajAccruedPaise(byajTerms(loan), ymd)
      - (loan.interestPaidTotalPaise ?? 0)
      - (loan.byajInterestWaivedPaise ?? 0),
  );
}

/** Byaj loan balances on a given date (no database writes). */
function balanceAsOf(loan, asOf) {
  const base =
    loan.interestType === INTEREST_TYPE.FLAT ? loan.principalPaise : loan.principalOutstandingPaise;
  const isActive = loan.status === LOAN_STATUS.ACTIVE;
  const interest = isActive ? byajOwedPaise(loan, formatDate(asOf)) : 0;
  return {
    principalOutstandingPaise: loan.principalOutstandingPaise,
    interestAccruedPaise: interest,
    totalOutstandingPaise: loan.principalOutstandingPaise + interest,
    monthlyInterestPaise: isActive
      ? interestPaise({
          basePaise: base,
          rateBps: loan.rateBps,
          ratePeriod: loan.ratePeriod,
          days: DAYS_PER_MONTH,
        })
      : 0,
  };
}

/**
 * What is still owed on one kisht: interest + principal only. Penalty is kept apart
 * (owner, 6 Dec 2026) — see kishtPenaltyLeftPaise.
 */
function kishtDuePaise(k) {
  return (
    k.totalPaise
    - (k.principalPaidPaise ?? 0)
    - (k.interestPaidPaise ?? 0)
    - (k.interestWaivedPaise ?? 0)
  );
}

/** Penalty of (effective) kishte: total (automatic + added), paid, waived, left. */
function penaltyTotals(kishte) {
  const t = { totalPaise: 0, paidPaise: 0, waivedPaise: 0, leftPaise: 0 };
  for (const k of kishte) {
    t.totalPaise += k.penaltyPaise ?? 0;
    t.paidPaise += k.penaltyPaidPaise ?? 0;
    t.waivedPaise += kishtPenaltyWaivedPaise(k);
    t.leftPaise += kishtPenaltyLeftPaise(k);
  }
  return t;
}

const KISHT_STATUS = Object.freeze({
  PAID: 'paid',
  OVERDUE: 'overdue', // due date passed, not fully paid
  DUE: 'due', // due today
  UPCOMING: 'upcoming',
});

/** Interest + principal paid on one kisht (penalty paid is counted apart). */
const kishtPaidPaise = (k) => (k.principalPaidPaise ?? 0) + (k.interestPaidPaise ?? 0);

/** Where one kisht stands on `today` ("YYYY-MM-DD"). */
function kishtStatus(k, today) {
  if (kishtDuePaise(k) <= 0) return KISHT_STATUS.PAID;
  const due = formatDate(k.dueOn);
  if (due < today) return KISHT_STATUS.OVERDUE;
  if (due === today) return KISHT_STATUS.DUE;
  return KISHT_STATUS.UPCOMING;
}

/**
 * Progress of an EMI / one-time loan on `asOf`: paid so far, what is late, what comes next.
 * A kisht due today is not late yet (tracker edge case 32).
 */
function scheduleProgress(loan, asOf) {
  const today = formatDate(asOf);
  const kishte = loan.installments ?? [];
  let paidPaise = 0;
  let payablePaise = 0;
  let paidCount = 0;
  let overdueCount = 0;
  let overdueAmountPaise = 0;
  let oldestOverdue = null;
  let next = null;
  for (const k of kishte) {
    paidPaise += kishtPaidPaise(k);
    payablePaise += k.totalPaise - (k.interestWaivedPaise ?? 0);
    const status = kishtStatus(k, today);
    if (status === KISHT_STATUS.PAID) paidCount += 1;
    if (status === KISHT_STATUS.OVERDUE) {
      overdueCount += 1;
      overdueAmountPaise += kishtDuePaise(k);
      oldestOverdue = oldestOverdue ?? formatDate(k.dueOn);
    }
    if (!next && (status === KISHT_STATUS.DUE || status === KISHT_STATUS.UPCOMING)) {
      next = { no: k.no, dueOn: formatDate(k.dueOn), amountPaise: kishtDuePaise(k) };
    }
  }
  return {
    paidPaise,
    payablePaise,
    paidCount,
    overdueCount,
    overdueAmountPaise,
    daysOverdue: oldestOverdue ? daysBetween(parseDate(oldestOverdue), asOf) : 0,
    next,
  };
}

/** Whole % (rounded down, so 99.6% never shows as 100% while something is left). */
const percentOf = (part, whole) => (whole > 0 ? Math.floor((part * 100) / whole) : 0);

/**
 * EMI / one-time balances: kishte left (interest + principal), penalty left, and the total
 * (kishte + penalty + pending charges). `installments` must be the effective kishte.
 */
function scheduleBalance(loan) {
  const kishte = loan.installments ?? [];
  const principalPaid = kishte.reduce((t, k) => t + (k.principalPaidPaise ?? 0), 0);
  const kishteLeftPaise = kishte.reduce((t, k) => t + kishtDuePaise(k), 0);
  const penaltyLeftPaise = kishte.reduce((t, k) => t + kishtPenaltyLeftPaise(k), 0);
  return {
    principalOutstandingPaise: loan.principalPaise - principalPaid,
    kishteLeftPaise,
    penaltyLeftPaise,
    totalOutstandingPaise: kishteLeftPaise + penaltyLeftPaise + (loan.pendingChargesPaise ?? 0),
  };
}

// ---------------------------------------------------------------------------
// Request -> loan document
// ---------------------------------------------------------------------------

/** The app sends rupees and %; the engine works in paise and basis points. */
function engineCharges(charges) {
  return charges.map((c) =>
    c.amount !== undefined
      ? { name: c.name, amountPaise: rupeesToPaise(c.amount) }
      : { name: c.name, percentBps: percentToBps(c.percent) },
  );
}

function engineInterest(interest) {
  return {
    mode: interest.mode,
    method: interest.method,
    rateBps: interest.ratePercent === undefined ? undefined : percentToBps(interest.ratePercent),
    ratePer: interest.ratePer,
    amountPaise: interest.amount === undefined ? undefined : rupeesToPaise(interest.amount),
  };
}

/** A legacy byaj body (no "kind") in the new shape. */
function fromLegacy(input) {
  return {
    kind: LOAN_KIND.BYAJ,
    borrowerId: input.borrowerId,
    principal: input.principal,
    givenOn: input.startDate,
    note: input.note,
    charges: [],
    chargesCollection: 'deduct',
    penalty: { amount: 0, graceDays: 0 },
    interest: {
      ratePercent: input.ratePercent,
      ratePer: input.ratePeriod,
      method: input.interestType === INTEREST_TYPE.FLAT ? METHOD.FLAT : METHOD.REDUCING,
    },
  };
}

/** What the schedule engine needs from a validated EMI / One-time request. */
function scheduleInput(input, principalPaise, interest, emiOverride = {}) {
  return {
    kind: input.kind,
    principalPaise,
    givenOn: input.givenOn,
    interest,
    upfrontInterest: input.upfrontInterest,
    emi: input.emi ? { ...input.emi, ...emiOverride } : input.emi,
    dueOn: input.dueOn,
  };
}

/**
 * First EMI later than usual (owner, 16 Dec 2026): the two choices for the review screen —
 * grace (no interest for the extra days, EMI as usual) or interest for the extra days.
 * Null when the first EMI is not later or the choice changes nothing.
 */
function firstDueChoice(input) {
  if (input.kind !== LOAN_KIND.EMI || !input.emi?.firstDueOn) return null;
  const principalPaise = rupeesToPaise(input.principal);
  const interest = engineInterest(input.interest);
  const build = (grace) =>
    buildSchedule(scheduleInput(input, principalPaise, interest, { firstDueGrace: grace }));
  const withGrace = build(true);
  if (!withGrace.graceMatters) return null;
  const withoutGrace = build(false);
  const summary = (sch) => ({
    installmentAmount: paiseToRupees(sch.installments[0].totalPaise),
    lastInstallmentAmount: paiseToRupees(sch.installments[sch.installments.length - 1].totalPaise),
    interestTotal: paiseToRupees(sch.interestPaise),
    installmentsTotal: paiseToRupees(sch.installmentsTotalPaise),
  });
  return {
    lateDays: withGrace.firstDueLateDays,
    grace: Boolean(input.emi.firstDueGrace),
    withGrace: summary(withGrace),
    withoutGrace: summary(withoutGrace),
  };
}

/**
 * Works out everything about a loan from the validated request: schedule, interest, charges,
 * payout. Pure (no database); used by both preview and create, so they always agree.
 */
function buildLoanFields(rawInput) {
  const input = rawInput.kind === 'legacy' ? fromLegacy(rawInput) : rawInput;
  const principalPaise = rupeesToPaise(input.principal);
  const startDate = parseDate(input.givenOn);
  const charges = engineCharges(input.charges ?? []);
  const common = {
    kind: input.kind,
    status: LOAN_STATUS.ACTIVE,
    principalPaise,
    ...assetFieldsFromInput(input),
    startDate,
    note: input.note,
    penaltyPaise: rupeesToPaise(input.penalty?.amount ?? 0),
    penaltyGraceDays: input.penalty?.graceDays ?? 0,
    principalOutstandingPaise: principalPaise,
    interestUnpaidPaise: 0,
  };

  if (input.kind === LOAN_KIND.BYAJ) {
    const payout = computePayout({
      principalPaise,
      charges,
      collection: input.chargesCollection,
    });
    return {
      ...common,
      rateBps: percentToBps(input.interest.ratePercent),
      ratePeriod: input.interest.ratePer,
      interestType:
        input.interest.method === METHOD.FLAT ? INTEREST_TYPE.FLAT : INTEREST_TYPE.REDUCING,
      interestAccruedTill: startDate,
      ...payoutFields(payout, charges, input.chargesCollection),
    };
  }

  const interest = engineInterest(input.interest);
  const schedule = buildSchedule(scheduleInput(input, principalPaise, interest));
  const payout = computePayout({
    principalPaise,
    charges,
    collection: input.chargesCollection,
    upfrontInterestPaise: schedule.upfrontInterestPaise,
  });

  return {
    ...common,
    interestMode: interest.mode,
    interestMethod: schedule.method,
    rateBps: interest.mode === INTEREST_MODE.RATE ? interest.rateBps : undefined,
    ratePer: interest.mode === INTEREST_MODE.RATE ? interest.ratePer : undefined,
    interestAmountPaise: interest.mode === INTEREST_MODE.AMOUNT ? interest.amountPaise : null,
    upfrontInterest: Boolean(input.upfrontInterest),
    frequency: input.kind === LOAN_KIND.EMI ? input.emi.frequency : undefined,
    weekdays:
      input.kind === LOAN_KIND.EMI && input.emi.frequency === 'daily'
        ? [...new Set(input.emi.weekdays ?? [0, 1, 2, 3, 4, 5, 6])].sort()
        : undefined,
    installments: schedule.installments.map((k) => ({
      no: k.no,
      dueOn: parseDate(k.dueOn),
      principalPaise: k.principalPaise,
      interestPaise: k.interestPaise,
      totalPaise: k.totalPaise,
    })),
    interestTotalPaise: schedule.interestPaise,
    upfrontInterestPaise: schedule.upfrontInterestPaise,
    installmentsTotalPaise: schedule.installmentsTotalPaise,
    firstDueGraceDays: schedule.graceDays || undefined,
    ...payoutFields(payout, charges, input.chargesCollection),
  };
}

function payoutFields(payout, requested, collection) {
  return {
    charges: payout.charges.map((c, i) => ({
      name: c.name,
      amountPaise: c.amountPaise,
      percentBps: requested[i].percentBps ?? null,
    })),
    chargesCollection: collection,
    chargesPaise: payout.chargesPaise,
    pendingChargesPaise: payout.pendingChargesPaise,
    payoutPaise: payout.payoutPaise,
  };
}

// ---------------------------------------------------------------------------
// Responses
// ---------------------------------------------------------------------------

function borrowerOf(loan) {
  if (!loan.borrowerId) return null;
  const b = loan.borrowerId;
  if (b.name === undefined) return { id: String(b) };
  const out = { id: b._id.toString(), name: b.name, mobile: b.mobile };
  // Only when the address was loaded (reports): "Rampur, Bareilly".
  if (b.address !== undefined) out.address = shortAddress(b.address);
  return out;
}

/** Fields every loan kind shares. */
function commonResponse(loan) {
  return {
    id: loan._id ? loan._id.toString() : null,
    loanNumber: loan.loanNumber ?? null,
    kind: kindOf(loan),
    status: loan.status ?? LOAN_STATUS.ACTIVE,
    borrower: borrowerOf(loan),
    // purpose, purposeOther, asset { vehicleNumber, chassisNumber, details }, numberPending
    ...assetResponse({ ...loan, status: loan.status ?? LOAN_STATUS.ACTIVE }),
    principal: paiseToRupees(loan.principalPaise),
    givenOn: formatDate(loan.startDate),
    note: loan.note ?? null,
    charges: (loan.charges ?? []).map((c) => ({
      name: c.name,
      amount: paiseToRupees(c.amountPaise),
      percent: c.percentBps === null || c.percentBps === undefined ? null : c.percentBps / 100,
    })),
    chargesTotal: paiseToRupees(loan.chargesPaise ?? 0),
    chargesCollection: loan.chargesCollection ?? 'deduct',
    pendingCharges: paiseToRupees(loan.pendingChargesPaise ?? 0),
    payout: paiseToRupees(loan.payoutPaise ?? loan.principalPaise),
    penalty: {
      amount: paiseToRupees(loan.penaltyPaise ?? 0),
      graceDays: loan.penaltyGraceDays ?? 0,
    },
    closedAt: loan.closedAt ? formatDate(new Date(loan.closedAt)) : null,
    lastPaymentOn: loan.lastPaymentOn ? formatDate(new Date(loan.lastPaymentOn)) : null,
    // A real moment (not a date): show the India day it happened on (BUG-10).
    cancelledAt: loan.cancelledAt ? indiaDate(new Date(loan.cancelledAt)) : null,
    cancelReason: loan.cancelReason ?? null,
    createdAt: loan.createdAt ?? null,
  };
}

/**
 * Byaj months whose due date has passed and whose byaj is not paid yet (interest is paid up to
 * interestAccruedTill). Amount = unpaid byaj up to the last such due date.
 */
function byajOverdue(loan, asOf) {
  const none = { count: 0, amountPaise: 0, daysOverdue: 0 };
  if (loan.status !== LOAN_STATUS.ACTIVE) return none;
  const late = byajLate(byajTerms(loan), loan.interestPaidTotalPaise ?? 0, formatDate(asOf));
  if (!late.count) return none;
  return {
    count: late.count,
    amountPaise: late.amountPaise,
    daysOverdue: daysBetween(parseDate(late.oldestDueOn), asOf),
  };
}

/**
 * Interest of an EMI / one-time loan: total (as scheduled), paid (incl. interest taken at
 * payout), waived (settle discount) and left. For statements and the interest report.
 */
function scheduleInterestSummary(loan) {
  const kishte = loan.installments ?? [];
  const upfront = loan.upfrontInterestPaise ?? 0;
  const total = loan.interestTotalPaise ?? kishte.reduce((t, k) => t + k.interestPaise, 0) + upfront;
  const paid = upfront + kishte.reduce((t, k) => t + (k.interestPaidPaise ?? 0), 0);
  const waived = kishte.reduce((t, k) => t + (k.interestWaivedPaise ?? 0), 0);
  return {
    total: paiseToRupees(total),
    paid: paiseToRupees(paid),
    waived: paiseToRupees(waived),
    left: paiseToRupees(Math.max(0, total - paid - waived)),
  };
}

/** Byaj loan: byaj counted up to `asOf`, paid, waived (settle discount), still owed. */
function byajInterestSummary(loan, asOf) {
  const paid = loan.interestPaidTotalPaise ?? 0;
  const waived = loan.byajInterestWaivedPaise ?? 0;
  const ymd = formatDate(asOf);
  const counted = loan.status === LOAN_STATUS.ACTIVE
    ? byajAccruedPaise(byajTerms(loan), ymd)
    : paid + waived; // closed: byaj stopped where it was settled
  return {
    total: paiseToRupees(counted),
    paid: paiseToRupees(paid),
    waived: paiseToRupees(waived),
    left: paiseToRupees(Math.max(0, counted - paid - waived)),
  };
}

function byajResponse(loan, asOf) {
  const balance = balanceAsOf(loan, asOf);
  const overdue = byajOverdue(loan, asOf);
  const penalty = loan.status === LOAN_STATUS.ACTIVE
    ? byajPenalty(loan, formatDate(asOf))
    : { duePaise: 0, totalPaise: 0, paidPaise: 0, waivedPaise: 0, lateMonths: 0 };
  const nextDueOn = nextByajDue(loan.startDate, asOf);
  return {
    asOf: formatDate(asOf),
    percentRepaid: percentOf(
      loan.principalPaise - loan.principalOutstandingPaise,
      loan.principalPaise,
    ),
    overdueCount: overdue.count,
    // Late byaj only; penalty is shown apart (owner, 6 Dec 2026).
    overdueAmount: paiseToRupees(overdue.amountPaise),
    daysOverdue: overdue.daysOverdue,
    nextDue:
      loan.status === LOAN_STATUS.ACTIVE
        ? { no: null, dueOn: nextDueOn, amount: paiseToRupees(balance.monthlyInterestPaise) }
        : null,
    ...commonResponse(loan),
    ratePercent: loan.rateBps / 100,
    ratePeriod: loan.ratePeriod,
    interestType: loan.interestType,
    startDate: formatDate(loan.startDate),
    asOf: formatDate(asOf),
    daysElapsed: daysBetween(loan.startDate, asOf),
    nextByajDueOn: nextDueOn,
    principalOutstanding: paiseToRupees(balance.principalOutstandingPaise),
    interestAccrued: paiseToRupees(balance.interestAccruedPaise),
    totalOutstanding: paiseToRupees(balance.totalOutstandingPaise + penalty.duePaise),
    kishteLeft: paiseToRupees(balance.totalOutstandingPaise),
    penaltyLeft: paiseToRupees(penalty.duePaise),
    penaltyTotal: paiseToRupees(penalty.totalPaise),
    penaltyPaid: paiseToRupees(penalty.paidPaise),
    penaltyWaived: paiseToRupees(penalty.waivedPaise),
    principalPaid: paiseToRupees(loan.principalPaise - loan.principalOutstandingPaise),
    interestSummary: byajInterestSummary(loan, asOf),
    monthlyInterest: paiseToRupees(balance.monthlyInterestPaise),
    byajPenalty: {
      lateMonths: penalty.lateMonths,
      total: paiseToRupees(penalty.totalPaise),
      paid: paiseToRupees(penalty.paidPaise),
      waived: paiseToRupees(penalty.waivedPaise),
      due: paiseToRupees(penalty.duePaise),
    },
  };
}

/** First monthly byaj date after `asOf` (byaj is due every month on the loan date). */
function nextByajDue(startDate, asOf) {
  const start = formatDate(startDate);
  const today = formatDate(asOf);
  let k = 1;
  while (addMonths(start, k) <= today) k += 1;
  return addMonths(start, k);
}

function scheduleResponse(saved, asOf, { withInstallments }) {
  // Kishte with today's penalty (automatic + added by hand) worked in.
  const loan = { ...saved, installments: effectiveKishte(saved, formatDate(asOf)) };
  const kishte = loan.installments;
  const first = kishte[0];
  const last = kishte[kishte.length - 1];
  const balance = scheduleBalance(loan);
  const penalty = penaltyTotals(kishte);
  const progress = scheduleProgress(loan, asOf);
  const today = formatDate(asOf);
  const response = {
    ...commonResponse(loan),
    interest: {
      mode: loan.interestMode,
      method: loan.interestMethod,
      ratePercent: loan.rateBps === undefined || loan.rateBps === null ? null : loan.rateBps / 100,
      ratePer: loan.ratePer ?? null,
      amount:
        loan.interestAmountPaise === null || loan.interestAmountPaise === undefined
          ? null
          : paiseToRupees(loan.interestAmountPaise),
    },
    upfrontInterest: Boolean(loan.upfrontInterest),
    frequency: loan.frequency ?? null,
    weekdays: loan.weekdays ?? null,
    installmentCount: kishte.length,
    installmentAmount: first ? paiseToRupees(first.totalPaise) : 0,
    lastInstallmentAmount: last ? paiseToRupees(last.totalPaise) : 0,
    firstDueOn: first ? formatDate(first.dueOn) : null,
    // Days the first EMI was moved later without extra interest (0 = none).
    firstDueGraceDays: loan.firstDueGraceDays ?? 0,
    lastDueOn: last ? formatDate(last.dueOn) : null,
    closesIn: last ? monthsAndDays(formatDate(loan.startDate), formatDate(last.dueOn)) : null,
    interestTotal: paiseToRupees(loan.interestTotalPaise ?? 0),
    upfrontInterestAmount: paiseToRupees(loan.upfrontInterestPaise ?? 0),
    installmentsTotal: paiseToRupees(loan.installmentsTotalPaise ?? 0),
    principalOutstanding: paiseToRupees(balance.principalOutstandingPaise),
    totalOutstanding: paiseToRupees(balance.totalOutstandingPaise),
    // Apart (owner, 6 Dec 2026): kishte (interest + principal) and penalty.
    kishteLeft: paiseToRupees(balance.kishteLeftPaise),
    penaltyLeft: paiseToRupees(balance.penaltyLeftPaise),
    penaltyTotal: paiseToRupees(penalty.totalPaise),
    penaltyPaid: paiseToRupees(penalty.paidPaise),
    penaltyWaived: paiseToRupees(penalty.waivedPaise),
    principalPaid: paiseToRupees(loan.principalPaise - balance.principalOutstandingPaise),
    interestSummary: scheduleInterestSummary(loan),
    asOf: today,
    paidTotal: paiseToRupees(progress.paidPaise),
    percentRepaid: percentOf(progress.paidPaise, progress.payablePaise),
    paidCount: progress.paidCount,
    overdueCount: progress.overdueCount,
    overdueAmount: paiseToRupees(progress.overdueAmountPaise),
    daysOverdue: progress.daysOverdue,
    nextDue: progress.next
      ? { no: progress.next.no, dueOn: progress.next.dueOn, amount: paiseToRupees(progress.next.amountPaise) }
      : null,
  };
  if (withInstallments) {
    response.installments = kishte.map((k) => ({
      no: k.no,
      dueOn: formatDate(k.dueOn),
      principal: paiseToRupees(k.principalPaise),
      interest: paiseToRupees(k.interestPaise),
      total: paiseToRupees(k.totalPaise),
      penalty: paiseToRupees(k.penaltyPaise ?? 0), // automatic + added by hand
      penaltyAuto: paiseToRupees(k.penaltyAutoPaise ?? 0),
      penaltyAdded: paiseToRupees(k.penaltyExtraPaise ?? 0),
      penaltyPaid: paiseToRupees(k.penaltyPaidPaise ?? 0),
      penaltyWaived: paiseToRupees(kishtPenaltyWaivedPaise(k)),
      paid: paiseToRupees(kishtPaidPaise(k)), // interest + principal
      due: paiseToRupees(kishtDuePaise(k)), // interest + principal left
      penaltyLeft: paiseToRupees(kishtPenaltyLeftPaise(k)),
      status: kishtStatus(k, today),
    }));
  }
  return response;
}

function toLoanResponse(loan, asOf, { withInstallments = true } = {}) {
  const response = kindOf(loan) === LOAN_KIND.BYAJ
    ? byajResponse(loan, asOf)
    : scheduleResponse(loan, asOf, { withInstallments });
  if (loan.status !== LOAN_STATUS.CANCELLED) return response;
  // A cancelled loan owes nothing and is never late (left out of every total).
  return {
    ...response,
    principalOutstanding: 0,
    totalOutstanding: 0,
    kishteLeft: 0,
    penaltyLeft: 0,
    interestSummary: response.interestSummary ? { ...response.interestSummary, left: 0 } : undefined,
    overdueCount: 0,
    overdueAmount: 0,
    daysOverdue: 0,
    nextDue: null,
    installments: response.installments?.map((k) => ({ ...k, due: 0, penaltyLeft: 0, status: 'cancelled' })),
  };
}

// ---------------------------------------------------------------------------
// Use cases
// ---------------------------------------------------------------------------

/**
 * Owner, 5 Dec 2026: new loans are EMI or One-time with flat interest only. Byaj and
 * Reducing (bank style) confused people. Loans already saved are not touched: they open,
 * collect, settle and report as before. ALLOW_OLD_LOAN_TYPES=true turns the old types back on.
 */
function assertLoanTypeOffered(input) {
  if (env.allowOldLoanTypes) return;
  const kind = input.kind === 'legacy' ? LOAN_KIND.BYAJ : input.kind;
  if (kind === LOAN_KIND.BYAJ) {
    throw new ApiError(400, 'Byaj loans are no longer given. Choose EMI or One-time.', undefined, {
      code: 'LOAN_TYPE_NOT_OFFERED',
    });
  }
  if (input.interest?.method === METHOD.REDUCING) {
    throw new ApiError(400, 'Only flat interest is used now. Reducing (bank style) is no longer given.', undefined, {
      code: 'INTEREST_TYPE_NOT_OFFERED',
    });
  }
}

/** Everything the review screen shows, without saving. Same maths as create. */
async function previewLoan(ownerId, input) {
  assertLoanTypeOffered(input);
  if (input.borrowerId) {
    const borrower = await borrowerRepository.findOne(ownerId, input.borrowerId);
    if (!borrower) throw ApiError.notFound('Borrower not found');
  }
  const fields = buildLoanFields(input);
  const loan = toLoanResponse(fields, parseDate(todayInIndia()));
  const choice = firstDueChoice(input);
  if (choice) loan.firstDueChoice = choice;
  delete loan.id;
  delete loan.loanNumber;
  delete loan.borrower;
  delete loan.closedAt;
  delete loan.createdAt;
  // Same vehicle / chassis number on another open loan: a warning, the lender may go on.
  const warnings = await numberWarnings(Loan, ownerId, fields.asset ?? {});
  return { loan, warnings };
}

const nextLoanNumber = (ownerId) => loanRepository.peekNextLoanNumber(ownerId);

const isDuplicate = (err, field) =>
  err && err.code === 11000 && err.keyPattern && err.keyPattern[field];

/** Same key + same details → the loan made the first time; same key + other details → 409. */
function replay(existing, fingerprint) {
  if (existing.idempotencyFingerprint && existing.idempotencyFingerprint !== fingerprint) {
    const amount = `₹${(existing.principalPaise / 100).toLocaleString('en-IN', { maximumFractionDigits: 2 })}`;
    throw ApiError.conflict(
      `${existing.loanNumber} for ${amount} was already saved a moment ago. Check Loans before adding again.`,
      { code: 'LOAN_ALREADY_SAVED', data: { loanId: existing._id.toString(), loanNumber: existing.loanNumber } },
    );
  }
  return { loan: toLoanResponse(existing, parseDate(todayInIndia())), replayed: true };
}

async function createLoan(ownerId, input, { idempotencyKey } = {}) {
  // The checked body: same shape and key order every time, so equal details hash equal.
  const fingerprint = idempotencyKey ? sha256(JSON.stringify(input)) : undefined;
  // Same request sent again (double tap, network retry): return the loan made the first time.
  if (idempotencyKey) {
    const existing = await loanRepository.findByIdempotencyKey(ownerId, idempotencyKey);
    if (existing) return replay(existing, fingerprint);
  }

  assertLoanTypeOffered(input);

  // The borrower must exist and belong to this owner; otherwise 404 (never reveal others' data).
  const borrower = await borrowerRepository.findOne(ownerId, input.borrowerId);
  if (!borrower) throw ApiError.notFound('Borrower not found');

  const fields = buildLoanFields(input);
  const base = { ...fields, ownerId, borrowerId: borrower._id, idempotencyKey, idempotencyFingerprint: fingerprint };

  const typed = input.loanNumber;
  if (typed && (await loanRepository.loanNumberTaken(ownerId, typed))) {
    throw ApiError.conflict(`${typed} is already used. Choose another loan number.`, {
      code: 'LOAN_NUMBER_TAKEN',
    });
  }

  for (let attempt = 0; attempt < MAX_NUMBER_ATTEMPTS; attempt += 1) {
    const loanNumber = typed || (await loanRepository.takeNextLoanNumber(ownerId));
    try {
      const created = await loanRepository.create({ ...base, loanNumber });
      // Stamp the borrower; if they were deleted at this same moment, take the loan back (BUG-5).
      if (!(await borrowerRepository.stampLoan(ownerId, borrower._id))) {
        await loanRepository.removeJustCreated(ownerId, created._id);
        throw ApiError.notFound('Borrower not found');
      }
      // Ledger: the money given (payments and undos are added in payments module).
      await Transaction.create({
        ownerId,
        loanId: created._id,
        borrowerId: created.borrowerId,
        type: Transaction.TRANSACTION_TYPE.DISBURSAL,
        date: created.startDate,
        amountPaise: created.payoutPaise ?? created.principalPaise,
      });
      const saved = await loanRepository.findOne(ownerId, created._id);
      const warnings = await numberWarnings(Loan, ownerId, saved.asset ?? {}, saved._id);
      return { loan: toLoanResponse(saved, parseDate(todayInIndia())), replayed: false, warnings };
    } catch (err) {
      if (isDuplicate(err, 'idempotencyKey')) {
        const existing = await loanRepository.findByIdempotencyKey(ownerId, idempotencyKey);
        return replay(existing, fingerprint);
      }
      if (!isDuplicate(err, 'loanNumber')) throw err;
      if (typed) {
        throw ApiError.conflict(`${typed} is already used. Choose another loan number.`, {
          code: 'LOAN_NUMBER_TAKEN',
        });
      }
      // An auto number the lender had typed by hand earlier: take the next one.
    }
  }
  throw new Error('Could not find a free loan number');
}

async function getLoan(ownerId, loanId, { asOf } = {}) {
  const loan = await loanRepository.findOne(ownerId, loanId);
  if (!loan) throw ApiError.notFound('Loan not found');

  const asOfDate = parseDate(asOf || todayInIndia());
  if (asOfDate < loan.startDate) {
    throw ApiError.badRequest('asOf cannot be before the loan start date');
  }
  return { ...toLoanResponse(loan, asOfDate), assetHistory: assetHistoryResponse(loan) };
}

const ASSET_HISTORY_LIMIT = 50;

/**
 * PATCH /loans/:loanId/asset — purpose, vehicle / chassis number, details only. Money is never
 * touched. Every real change is kept in assetHistory. Cancelled loans cannot be changed.
 */
async function updateAsset(ownerId, loanId, body) {
  const loan = await loanRepository.findOne(ownerId, loanId);
  if (!loan) throw ApiError.notFound('Loan not found');
  if (loan.status === LOAN_STATUS.CANCELLED) {
    throw ApiError.conflict('This loan was cancelled, so it cannot be changed.', { code: 'LOAN_CANCELLED' });
  }
  const { set, unset, changes, next } = assetPatch(loan, body);
  if (changes.length) {
    const update = { $push: { assetHistory: { $each: [{ at: new Date(), changes }], $slice: -ASSET_HISTORY_LIMIT } } };
    if (Object.keys(set).length) update.$set = set;
    if (Object.keys(unset).length) update.$unset = unset;
    await Loan.updateOne({ _id: loan._id, ownerId, status: { $ne: LOAN_STATUS.CANCELLED } }, update);
  }
  const saved = await loanRepository.findOne(ownerId, loanId);
  const warnings = changes.length
    ? await numberWarnings(
      Loan,
      ownerId,
      {
        vehicleKey: changes.some((c) => c.field === 'vehicleNumber') ? saved.asset?.vehicleKey : undefined,
        chassisKey: changes.some((c) => c.field === 'chassisNumber') ? saved.asset?.chassisKey : undefined,
      },
      saved._id,
    )
    : [];
  return {
    loan: { ...toLoanResponse(saved, parseDate(todayInIndia())), assetHistory: assetHistoryResponse(saved) },
    warnings,
    changed: changes.length > 0,
    next,
  };
}

/** Dealer names used on this owner's loans, for filters. */
const listDealers = (ownerId) => dealersUsed(Loan, ownerId);

async function listLoans(ownerId, query) {
  const searchBorrowerIds = query.search
    ? await borrowerRepository.idsMatching(ownerId, query.search)
    : [];
  const rows = await loanRepository.list(ownerId, { ...query, searchBorrowerIds });
  const hasMore = rows.length > query.limit;
  const page = hasMore ? rows.slice(0, query.limit) : rows;
  const today = parseDate(todayInIndia());
  return {
    items: page.map((loan) => toLoanResponse(loan, today, { withInstallments: false })),
    nextCursor: hasMore ? page[page.length - 1]._id.toString() : null,
  };
}

/** Loans per status for the list tabs: { active, closed }. */
const countLoans = (ownerId) => loanRepository.countByStatus(ownerId);

/** Open vehicle loans still waiting for the vehicle number. */
const countNumberPending = (ownerId) => loanRepository.countNumberPending(ownerId);

/** Map borrowerId -> { activeCount, totalOutstanding } for the borrower list. */
async function summarizeByBorrower(ownerId, borrowerIds) {
  const summaries = new Map();
  if (!borrowerIds.length) return summaries;
  const today = parseDate(todayInIndia());
  const loans = await loanRepository.activeForBorrowers(ownerId, borrowerIds);
  for (const loan of loans) {
    const key = loan.borrowerId.toString();
    const current = summaries.get(key) || { activeCount: 0, totalOutstandingPaise: 0 };
    current.activeCount += 1;
    current.totalOutstandingPaise +=
      kindOf(loan) === LOAN_KIND.BYAJ
        ? balanceAsOf({ ...loan, status: LOAN_STATUS.ACTIVE }, today).totalOutstandingPaise
          + byajPenalty(loan, formatDate(today)).duePaise
        : scheduleBalance({ ...loan, installments: effectiveKishte(loan, formatDate(today)) })
          .totalOutstandingPaise;
    summaries.set(key, current);
  }
  for (const [key, s] of summaries) {
    summaries.set(key, {
      activeCount: s.activeCount,
      totalOutstanding: paiseToRupees(s.totalOutstandingPaise),
    });
  }
  return summaries;
}

module.exports = {
  updateAsset,
  countNumberPending,
  // maths (exported for unit tests)
  interestPaise,
  balanceAsOf,
  daysBetween,
  rupeesToPaise,
  buildLoanFields,
  toLoanResponse,
  kishtDuePaise,
  kishtPaidPaise,
  penaltyTotals,
  byajOwedPaise,
  formatDate,
  // use cases
  previewLoan,
  listDealers,
  assertLoanTypeOffered,
  nextLoanNumber,
  createLoan,
  getLoan,
  listLoans,
  countLoans,
  summarizeByBorrower,
};
