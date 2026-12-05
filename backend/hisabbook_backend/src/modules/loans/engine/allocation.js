/**
 * Where a payment goes (pure functions). Tracker section 3.7:
 * charges still to collect first (owner, P13), then the oldest unpaid kisht —
 * inside a kisht penalty → interest → principal — and the rest to the next kisht.
 * Byaj loans: charges → penalty → byaj up to the payment date → principal.
 * Paying more than is due is refused (never kept silently).
 */
const ApiError = require('../../../utils/ApiError');

const tooMuch = (duePaise) =>
  ApiError.badRequest(
    `This is more than what is due (₹${(duePaise / 100).toFixed(2)}). Enter ₹${(duePaise / 100).toFixed(2)} or less.`,
  );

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

/**
 * Splits `amountPaise` over an EMI / one-time loan.
 * Returns { chargesPaise, penaltyPaise, interestPaise, principalPaise, kishte: [{ no, ... }] }.
 */
function allocateSchedulePayment({ installments, pendingChargesPaise = 0 }, amountPaise) {
  const due = scheduleDuePaise({ installments, pendingChargesPaise });
  if (amountPaise > due) throw tooMuch(due);

  let rest = amountPaise;
  const take = (available) => {
    const used = Math.max(0, Math.min(rest, available));
    rest -= used;
    return used;
  };

  const chargesPaise = take(pendingChargesPaise);
  const kishte = [];
  for (const k of [...installments].sort((a, b) => a.no - b.no)) {
    if (rest === 0) break;
    const l = left(k);
    const part = {
      no: k.no,
      penaltyPaise: take(l.penalty),
      interestPaise: take(l.interest),
      principalPaise: take(l.principal),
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
    closesLoan: amountPaise === due,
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
) {
  const due = pendingChargesPaise + penaltyDuePaise + interestDuePaise + principalOutstandingPaise;
  if (amountPaise > due) throw tooMuch(due);
  let rest = amountPaise;
  const take = (available) => {
    const used = Math.max(0, Math.min(rest, available));
    rest -= used;
    return used;
  };
  const chargesPaise = take(pendingChargesPaise);
  const penaltyPaise = take(penaltyDuePaise);
  const interestPaise = take(interestDuePaise);
  const principalPaise = take(principalOutstandingPaise);
  return {
    chargesPaise,
    penaltyPaise,
    interestPaise,
    principalPaise,
    kishte: [],
    closesLoan: amountPaise === due,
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
  interestLeftPaise,
  allocateDiscount,
  applyDiscount,
  scheduleDuePaise,
  allocateSchedulePayment,
  applyToInstallments,
  allocateByajPayment,
};
