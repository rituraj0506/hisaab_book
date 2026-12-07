/**
 * Where a payment goes (pure functions). Every payment has a purpose (owner, 6 Dec 2026 —
 * penalty is kept apart from the kisht so borrowers are never confused):
 *  - 'kisht'   (default): charges still to collect (P13) → oldest unpaid kisht interest →
 *              principal → next kisht. Never touches penalty.
 *  - 'penalty': penalty only, oldest kisht's penalty first; any part of it.
 *  - 'all'     (settling early): charges → per kisht penalty → interest → principal.
 * Byaj loans: 'kisht' = charges → byaj up to the payment date → principal; 'penalty' = penalty;
 * 'all' = charges → penalty → byaj → principal.
 * Paying more than is due for the purpose is refused (never kept silently).
 */
const ApiError = require('../../../utils/ApiError');

const PURPOSE = Object.freeze({ KISHT: 'kisht', PENALTY: 'penalty', ALL: 'all' });

const rupees = (paise) => `₹${(paise / 100).toFixed(2)}`;

function tooMuch(duePaise, purpose = PURPOSE.ALL) {
  if (purpose === PURPOSE.PENALTY) {
    return ApiError.badRequest(
      duePaise > 0
        ? `Penalty left is ${rupees(duePaise)}. Enter ${rupees(duePaise)} or less.`
        : 'There is no penalty to pay on this loan.',
    );
  }
  if (purpose === PURPOSE.KISHT) {
    return ApiError.badRequest(
      `This is more than the kishte still due (${rupees(duePaise)}). Enter ${rupees(duePaise)} or less. Penalty is paid separately.`,
    );
  }
  return ApiError.badRequest(
    `This is more than what is due (${rupees(duePaise)}). Enter ${rupees(duePaise)} or less.`,
  );
}

const left = (k) => ({
  // Never below 0: a waived penalty can later vanish (paid in time after all, P6).
  penalty: Math.max(0, (k.penaltyPaise ?? 0) - (k.penaltyPaidPaise ?? 0) - (k.penaltyWaivedPaise ?? 0)),
  interest: k.interestPaise - (k.interestPaidPaise ?? 0) - (k.interestWaivedPaise ?? 0),
  principal: k.principalPaise - (k.principalPaidPaise ?? 0),
});

/** Everything still owed on an EMI / one-time loan, in paise. */
function scheduleDuePaise({ installments, pendingChargesPaise = 0 }) {
  return installments.reduce((t, k) => {
    const l = left(k);
    return t + l.penalty + l.interest + l.principal;
  }, pendingChargesPaise);
}

/** Kishte (interest + principal) and penalty still owed, in paise. */
function scheduleParts({ installments, pendingChargesPaise = 0 }) {
  let kishtePaise = 0;
  let penaltyPaise = 0;
  for (const k of installments) {
    const l = left(k);
    kishtePaise += l.interest + l.principal;
    penaltyPaise += l.penalty;
  }
  return { chargesPaise: pendingChargesPaise, kishtePaise, penaltyPaise };
}

/** The most a payment of this purpose can be. */
function limitFor(parts, purpose) {
  if (purpose === PURPOSE.PENALTY) return parts.penaltyPaise;
  if (purpose === PURPOSE.KISHT) return parts.chargesPaise + parts.kishtePaise;
  return parts.chargesPaise + parts.kishtePaise + parts.penaltyPaise;
}

/**
 * Splits `amountPaise` over an EMI / one-time loan for a purpose (see top of file).
 * Returns { chargesPaise, penaltyPaise, interestPaise, principalPaise, kishte: [{ no, ... }],
 *   closesLoan, duePaise (most this purpose can take) }.
 */
function allocateSchedulePayment({ installments, pendingChargesPaise = 0 }, amountPaise, purpose = PURPOSE.KISHT) {
  const parts = scheduleParts({ installments, pendingChargesPaise });
  const due = limitFor(parts, purpose);
  if (amountPaise > due || (purpose === PURPOSE.PENALTY && due === 0)) throw tooMuch(due, purpose);
  const everything = limitFor(parts, PURPOSE.ALL);
  const withPenalty = purpose !== PURPOSE.KISHT;
  const withKisht = purpose !== PURPOSE.PENALTY;

  let rest = amountPaise;
  const take = (available) => {
    const used = Math.max(0, Math.min(rest, available));
    rest -= used;
    return used;
  };

  const chargesPaise = withKisht ? take(pendingChargesPaise) : 0;
  const kishte = [];
  for (const k of [...installments].sort((a, b) => a.no - b.no)) {
    if (rest === 0) break;
    const l = left(k);
    const part = {
      no: k.no,
      penaltyPaise: withPenalty ? take(l.penalty) : 0,
      interestPaise: withKisht ? take(l.interest) : 0,
      principalPaise: withKisht ? take(l.principal) : 0,
    };
    if (part.penaltyPaise + part.interestPaise + part.principalPaise > 0) kishte.push(part);
  }

  const sum = (key) => kishte.reduce((t, p) => t + p[key], 0);
  return {
    chargesPaise,
    penaltyPaise: sum('penaltyPaise'),
    interestPaise: sum('interestPaise'),
    principalPaise: sum('principalPaise'),
    kishte,
    // The loan closes only when nothing at all is left (kishte, penalty, charges).
    closesLoan: amountPaise === everything,
    duePaise: due,
  };
}

/**
 * The kishte after adding (sign +1) or taking back (sign −1, undo) an allocation.
 * Never mutates the input.
 */
function applyToInstallments(installments, kishte, sign = 1) {
  const byNo = new Map(kishte.map((p) => [p.no, p]));
  return installments.map((k) => {
    const p = byNo.get(k.no);
    if (!p) return { ...k };
    return {
      ...k,
      penaltyPaidPaise: (k.penaltyPaidPaise ?? 0) + sign * p.penaltyPaise,
      interestPaidPaise: (k.interestPaidPaise ?? 0) + sign * p.interestPaise,
      principalPaidPaise: (k.principalPaidPaise ?? 0) + sign * p.principalPaise,
    };
  });
}

/**
 * Splits `amountPaise` over a byaj loan.
 * `interestDuePaise` = byaj not paid up to the payment date.
 */
function allocateByajPayment(
  { principalOutstandingPaise, interestDuePaise, penaltyDuePaise = 0, pendingChargesPaise = 0 },
  amountPaise,
  purpose = PURPOSE.KISHT,
) {
  const parts = {
    chargesPaise: pendingChargesPaise,
    kishtePaise: interestDuePaise + principalOutstandingPaise,
    penaltyPaise: penaltyDuePaise,
  };
  const due = limitFor(parts, purpose);
  if (amountPaise > due || (purpose === PURPOSE.PENALTY && due === 0)) throw tooMuch(due, purpose);
  const everything = limitFor(parts, PURPOSE.ALL);
  const withPenalty = purpose !== PURPOSE.KISHT;
  const withKisht = purpose !== PURPOSE.PENALTY;
  let rest = amountPaise;
  const take = (available) => {
    const used = Math.max(0, Math.min(rest, available));
    rest -= used;
    return used;
  };
  const chargesPaise = withKisht ? take(pendingChargesPaise) : 0;
  const penaltyPaise = withPenalty ? take(penaltyDuePaise) : 0;
  const interestPaise = withKisht ? take(interestDuePaise) : 0;
  const principalPaise = withKisht ? take(principalOutstandingPaise) : 0;
  return {
    chargesPaise,
    penaltyPaise,
    interestPaise,
    principalPaise,
    kishte: [],
    closesLoan: amountPaise === everything,
    duePaise: due,
  };
}

/** Interest still to collect on an EMI / one-time loan (what a discount can come from). */
const interestLeftPaise = (installments) =>
  installments.reduce((t, k) => t + Math.max(0, left(k).interest), 0);

/**
 * Settling early (P7): a discount on the interest still left, taken from the last kisht
 * backwards (the future interest is what is let go). Returns [{ no, interestPaise }].
 */
function allocateDiscount(installments, discountPaise) {
  const available = interestLeftPaise(installments);
  if (discountPaise > available) {
    throw ApiError.badRequest(
      `The discount can be at most the interest still left (₹${(available / 100).toFixed(2)}).`,
    );
  }
  let rest = discountPaise;
  const parts = [];
  for (const k of [...installments].sort((a, b) => b.no - a.no)) {
    if (rest === 0) break;
    const take = Math.min(rest, Math.max(0, left(k).interest));
    if (take > 0) {
      parts.push({ no: k.no, interestPaise: take });
      rest -= take;
    }
  }
  return parts.sort((a, b) => a.no - b.no);
}

/** The kishte after letting go (sign +1) or taking back (−1, undo) a discount. */
function applyDiscount(installments, discountKishte, sign = 1) {
  const byNo = new Map(discountKishte.map((p) => [p.no, p.interestPaise]));
  return installments.map((k) =>
    byNo.has(k.no)
      ? { ...k, interestWaivedPaise: (k.interestWaivedPaise ?? 0) + sign * byNo.get(k.no) }
      : { ...k },
  );
}

module.exports = {
  PURPOSE,
  scheduleParts,
  interestLeftPaise,
  allocateDiscount,
  applyDiscount,
  scheduleDuePaise,
  allocateSchedulePayment,
  applyToInstallments,
  allocateByajPayment,
};
