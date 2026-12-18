/**
 * A saved loan's penalties on a date: the automatic part (worked out from the rule and dates)
 * plus what the lender added, minus what was paid or waived. Used by loans and payments, so a
 * screen, a payment and an undo always see the same numbers.
 */
const { INTEREST_TYPE } = require('../../constants/loan_status');
const { kishtAutoPenaltyPaise, byajLateMonths, byajLateDueDates } = require('./engine');

const ymd = (d) => (d ? new Date(d).toISOString().slice(0, 10) : null);

/**
 * Kishte with `penaltyPaise` = automatic + added by hand, on `asOf` ("YYYY-MM-DD").
 * Also `penaltyExtraPaise` (by hand) and `penaltyAutoPaise`, for showing.
 */
function effectiveKishte(loan, asOf) {
  return (loan.installments ?? []).map((k) => {
    const auto = kishtAutoPenaltyPaise(
      {
        dueOn: ymd(k.dueOn),
        clearedOn: ymd(k.clearedOn),
        rulePaise: loan.penaltyPaise ?? 0,
        graceDays: loan.penaltyGraceDays ?? 0,
      },
      asOf,
    );
    const extra = k.penaltyPaise ?? 0;
    return { ...k, penaltyAutoPaise: auto, penaltyExtraPaise: extra, penaltyPaise: auto + extra };
  });
}

/**
 * Waive of one (effective) kisht as it counts now: at most the penalty still there after
 * what was paid. A waive can be bigger when the automatic penalty went away later (a
 * back-dated payment showed the kisht was paid in time) — BUG-14. The history keeps the
 * full waive entry; totals use this, so total = paid + waived + left always holds.
 */
const kishtPenaltyWaivedPaise = (k) =>
  Math.min(k.penaltyWaivedPaise ?? 0, Math.max(0, (k.penaltyPaise ?? 0) - (k.penaltyPaidPaise ?? 0)));

/** Penalty still to collect on one (effective) kisht, never below 0. */
const kishtPenaltyLeftPaise = (k) =>
  Math.max(0, (k.penaltyPaise ?? 0) - (k.penaltyPaidPaise ?? 0) - (k.penaltyWaivedPaise ?? 0));

/**
 * Back to what is stored after a payment or undo: the hand-added penalty stays as it was,
 * and `clearedOn` follows principal + interest (set to `paidOn` when they become fully paid).
 */
function toStoredKishte(applied, paidOn) {
  return applied.map((k) => {
    const { penaltyAutoPaise, penaltyExtraPaise, ...rest } = k;
    const left = k.principalPaise - (k.principalPaidPaise ?? 0)
      + k.interestPaise - (k.interestPaidPaise ?? 0) - (k.interestWaivedPaise ?? 0);
    return {
      ...rest,
      penaltyPaise: penaltyExtraPaise ?? k.penaltyPaise ?? 0,
      clearedOn: left > 0 ? null : (k.clearedOn ?? paidOn),
    };
  });
}

/** A byaj loan's terms in the engine's shape. */
function byajTerms(loan) {
  return {
    startOn: ymd(loan.startDate),
    principalPaise: loan.principalPaise,
    rateBps: loan.rateBps,
    ratePeriod: loan.ratePeriod,
    flat: loan.interestType === INTEREST_TYPE.FLAT,
    history: (loan.principalHistory ?? []).map((h) => ({ on: ymd(h.on), outstandingPaise: h.outstandingPaise })),
  };
}

/** Byaj loan penalty on `asOf`. */
function byajPenalty(loan, asOf) {
  const rule = loan.penaltyPaise ?? 0;
  const paidLog = (loan.interestPaidLog ?? []).map((p) => ({ on: ymd(p.on), totalPaise: p.totalPaise }));
  const lateMonths = rule ? byajLateMonths(byajTerms(loan), paidLog, loan.penaltyGraceDays ?? 0, asOf) : 0;
  const autoPaise = lateMonths * rule;
  const extraPaise = loan.byajPenaltyExtraPaise ?? 0;
  const paidPaise = loan.byajPenaltyPaidPaise ?? 0;
  const waivedPaise = loan.byajPenaltyWaivedPaise ?? 0;
  return {
    lateMonths,
    autoPaise,
    extraPaise,
    paidPaise,
    waivedPaise,
    totalPaise: autoPaise + extraPaise,
    duePaise: Math.max(0, autoPaise + extraPaise - paidPaise - waivedPaise),
  };
}

/**
 * Byaj loan penalty of the late months due `from` … `to` (reports by date, owner 18 Dec 2026).
 * Penalty paid and waived are kept as one sum on the loan, so they are counted against the
 * oldest late month first (paid, then waived). Penalty added by hand has no month: it shows
 * only in the all-time report. Closed loans: none (as in byajPenalty's report use).
 */
function byajPenaltyInRange(loan, asOf, from, to) {
  const rule = loan.penaltyPaise ?? 0;
  const none = { totalPaise: 0, paidPaise: 0, waivedPaise: 0, leftPaise: 0 };
  if (!rule) return none;
  const paidLog = (loan.interestPaidLog ?? []).map((p) => ({ on: ymd(p.on), totalPaise: p.totalPaise }));
  const late = byajLateDueDates(byajTerms(loan), paidLog, loan.penaltyGraceDays ?? 0, asOf);
  let paidPool = loan.byajPenaltyPaidPaise ?? 0;
  let waivedPool = loan.byajPenaltyWaivedPaise ?? 0;
  const t = { ...none };
  for (const d of late) {
    const paid = Math.min(rule, paidPool);
    paidPool -= paid;
    const waived = Math.min(rule - paid, waivedPool);
    waivedPool -= waived;
    if (d < from || d > to) continue;
    t.totalPaise += rule;
    t.paidPaise += paid;
    t.waivedPaise += waived;
    t.leftPaise += rule - paid - waived;
  }
  return t;
}

module.exports = { byajPenaltyInRange, effectiveKishte, kishtPenaltyLeftPaise, kishtPenaltyWaivedPaise, toStoredKishte, byajTerms, byajPenalty };
