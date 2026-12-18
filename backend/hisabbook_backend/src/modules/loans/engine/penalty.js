/**
 * Late-payment penalty (tracker 3.6, decisions P2, P3, P6). Pure functions.
 *
 * The rule on a loan: ₹ `rulePaise` once per kisht (or byaj month) that is not fully paid by
 * its due date + `graceDays`. It is never stored: it is worked out from dates every time, so a
 * back-dated payment that cleared the kisht in time removes it (P6), an undo brings it back,
 * and it can never be added twice. Only the lender's own changes are stored (extra / waived).
 */
const { addDays } = require('./dates');
const { byajAccruedPaise, byajDueDates } = require('./byaj');

/** Last day a kisht can be paid without penalty. */
const penaltyCutoff = (dueOn, graceDays) => addDays(dueOn, graceDays ?? 0);

/**
 * Automatic penalty of one kisht on `asOf`.
 * `clearedOn` = day its principal + interest were fully paid (null = not yet).
 */
function kishtAutoPenaltyPaise({ dueOn, clearedOn, rulePaise, graceDays }, asOf) {
  if (!rulePaise) return 0;
  const cutoff = penaltyCutoff(dueOn, graceDays);
  if (asOf <= cutoff) return 0; // still within the grace days
  if (clearedOn && clearedOn <= cutoff) return 0; // paid in time
  return rulePaise;
}

/**
 * Byaj loans: how many months were late (byaj due on that date not paid by date + grace),
 * as of `asOf`. `paidLog` = [{ on, totalPaise }]: all byaj paid so far after each payment.
 */
function byajLateMonths(terms, paidLog, graceDays, asOf) {
  return byajLateDueDates(terms, paidLog, graceDays, asOf).length;
}

/** The due dates of those late byaj months, oldest first (reports by date, 18 Dec 2026). */
function byajLateDueDates(terms, paidLog, graceDays, asOf) {
  const paidBy = (day) => {
    let total = 0;
    for (const p of paidLog) if (p.on <= day) total = p.totalPaise;
    return total;
  };
  const late = [];
  for (const d of byajDueDates(terms.startOn, asOf)) {
    const cutoff = penaltyCutoff(d, graceDays);
    if (asOf <= cutoff) continue;
    if (paidBy(cutoff) < byajAccruedPaise(terms, d)) late.push(d);
  }
  return late;
}

module.exports = { penaltyCutoff, kishtAutoPenaltyPaise, byajLateMonths, byajLateDueDates };
