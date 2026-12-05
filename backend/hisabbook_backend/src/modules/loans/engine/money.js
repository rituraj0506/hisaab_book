/**
 * Money helpers. All money is integer paise; rates are basis points (1% = 100 bps).
 * Division always rounds half-up to the paisa, done in BigInt so big amounts stay exact.
 */

const BPS_PER_UNIT = 10000; // 100% = 10000 bps

/** num / den rounded half-up. BigInt in, BigInt out. num >= 0, den > 0. */
function divRoundHalfUp(num, den) {
  return (num * 2n + den) / (2n * den);
}

/** (a × b) / c rounded half-up, for non-negative safe integers. */
function mulDivRound(a, b, c) {
  return Number(divRoundHalfUp(BigInt(a) * BigInt(b), BigInt(c)));
}

/** bps % of an amount, e.g. 2.5% (250 bps) of ₹1,00,000 = ₹2,500. */
function percentOfPaise(basePaise, bps) {
  return mulDivRound(basePaise, bps, BPS_PER_UNIT);
}

const rupeesToPaise = (rupees) => Math.round(rupees * 100);
const paiseToRupees = (paise) => paise / 100;
const percentToBps = (percent) => Math.round(percent * 100);

module.exports = {
  BPS_PER_UNIT,
  divRoundHalfUp,
  mulDivRound,
  percentOfPaise,
  rupeesToPaise,
  paiseToRupees,
  percentToBps,
};
