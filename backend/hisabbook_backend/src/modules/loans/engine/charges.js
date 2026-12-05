/**
 * Charges at payout (processing fee, insurance, document charges …) and the amount the
 * borrower gets in hand. Kishte are always made on the full loan amount; charges never
 * carry interest or penalty. Tracker section 3.5.
 */
const ApiError = require('../../../utils/ApiError');
const { percentOfPaise } = require('./money');

const CHARGES_COLLECTION = Object.freeze({
  DEDUCT: 'deduct', // cut from the payout (default)
  SEPARATE: 'separate', // borrower gets the full amount; charges stay pending
});

const MAX_CHARGE_BPS = 10000; // 100%

const bad = (message) => ApiError.badRequest(message);

/** One charge in paise. Give either amountPaise or percentBps (of the loan amount). */
function chargeAmount(principalPaise, charge) {
  const hasAmount = charge.amountPaise !== undefined;
  const hasPercent = charge.percentBps !== undefined;
  if (hasAmount === hasPercent) throw bad(`${charge.name}: give an amount or a %, not both`);
  if (hasAmount) {
    if (!Number.isSafeInteger(charge.amountPaise) || charge.amountPaise < 0) {
      throw bad(`${charge.name} must be 0 or more`);
    }
    return charge.amountPaise;
  }
  if (!Number.isSafeInteger(charge.percentBps) || charge.percentBps < 0
      || charge.percentBps > MAX_CHARGE_BPS) {
    throw bad(`${charge.name} must be between 0% and 100%`);
  }
  return percentOfPaise(principalPaise, charge.percentBps);
}

/**
 * input = { principalPaise, charges: [{ name, amountPaise } | { name, percentBps }],
 *           collection: 'deduct' | 'separate', upfrontInterestPaise }
 * Upfront interest (flat loans) is always cut from the payout.
 */
function computePayout({
  principalPaise,
  charges = [],
  collection = CHARGES_COLLECTION.DEDUCT,
  upfrontInterestPaise = 0,
}) {
  if (!Object.values(CHARGES_COLLECTION).includes(collection)) {
    throw bad('Charges must be cut from the payout or collected separately');
  }
  const names = new Set();
  const lines = charges.map((c) => {
    const name = typeof c.name === 'string' ? c.name.trim() : '';
    if (!name) throw bad('Every charge needs a name');
    if (names.has(name.toLowerCase())) throw bad(`${name} is added twice`);
    names.add(name.toLowerCase());
    return { name, amountPaise: chargeAmount(principalPaise, { ...c, name }) };
  });

  const chargesPaise = lines.reduce((sum, c) => sum + c.amountPaise, 0);
  const deductedPaise =
    (collection === CHARGES_COLLECTION.DEDUCT ? chargesPaise : 0) + upfrontInterestPaise;
  const payoutPaise = principalPaise - deductedPaise;
  if (payoutPaise <= 0) {
    throw bad('Charges and upfront interest must be less than the loan amount');
  }
  return {
    charges: lines,
    chargesPaise,
    deductedPaise,
    pendingChargesPaise: collection === CHARGES_COLLECTION.SEPARATE ? chargesPaise : 0,
    payoutPaise,
  };
}

module.exports = { CHARGES_COLLECTION, chargeAmount, computePayout };
