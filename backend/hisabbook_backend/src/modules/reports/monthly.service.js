/**
 * Graphs page: money that came in during one month, split into principal, interest, penalty
 * and charges (the pie). Cash basis like Kamai: counted on the payment date, undone payments
 * never count. Upfront interest / charges kept back at payout are NOT here (no money came in);
 * the Profit report still counts them.
 */
const mongoose = require('mongoose');
const Transaction = require('../transactions/transaction.model');
const { todayInIndia } = require('../loans/loan.validation');
const { formatDate } = require('../loans/loan.service');

const MONTH_NAMES = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];
const toRupees = (paise) => paise / 100;

const lastDayOfMonth = (ym) => {
  const [y, m] = ym.split('-').map(Number);
  return `${ym}-${String(new Date(Date.UTC(y, m, 0)).getUTCDate()).padStart(2, '0')}`;
};

/** "2025-04" → "Apr 2025". */
const monthLabel = (ym) => `${MONTH_NAMES[Number(ym.slice(5, 7)) - 1]} ${ym.slice(0, 4)}`;

/**
 * @param {string} ownerId
 * @param {{ month?: string }} query  YYYY-MM; default this month (India time)
 */
async function getMonthly(ownerId, { month } = {}) {
  const today = todayInIndia();
  const thisMonth = today.slice(0, 7);
  const ym = month ?? thisMonth;
  const from = `${ym}-01`;
  const to = lastDayOfMonth(ym);
  const owner = new mongoose.Types.ObjectId(String(ownerId));
  const live = { ownerId: owner, type: Transaction.TRANSACTION_TYPE.PAYMENT, reversedAt: null };

  const [sums] = await Transaction.aggregate([
    { $match: { ...live, date: { $gte: new Date(`${from}T00:00:00Z`), $lte: new Date(`${to}T00:00:00Z`) } } },
    {
      $group: {
        _id: null,
        principalPaise: { $sum: { $ifNull: ['$allocation.principalPaise', 0] } },
        interestPaise: { $sum: { $ifNull: ['$allocation.interestPaise', 0] } },
        penaltyPaise: { $sum: { $ifNull: ['$allocation.penaltyPaise', 0] } },
        chargesPaise: { $sum: { $ifNull: ['$allocation.chargesPaise', 0] } },
        payments: { $sum: 1 },
        loans: { $addToSet: '$loanId' },
      },
    },
  ]);
  const first = await Transaction.findOne(live).sort({ date: 1 }).select('date').lean();

  const p = sums ?? { principalPaise: 0, interestPaise: 0, penaltyPaise: 0, chargesPaise: 0, payments: 0, loans: [] };
  const profitPaise = p.interestPaise + p.penaltyPaise + p.chargesPaise;
  return {
    asOf: today,
    month: ym,
    label: monthLabel(ym),
    from,
    to,
    current: ym === thisMonth,
    future: ym > thisMonth,
    // Earliest month with a payment (for the "previous month" arrow); this month if none.
    firstMonth: first ? formatDate(first.date).slice(0, 7) : thisMonth,
    lastMonth: thisMonth,
    collected: {
      principal: toRupees(p.principalPaise),
      interest: toRupees(p.interestPaise),
      penalty: toRupees(p.penaltyPaise),
      charges: toRupees(p.chargesPaise),
      total: toRupees(p.principalPaise + profitPaise),
    },
    profit: toRupees(profitPaise),
    payments: p.payments,
    loans: p.loans.length,
  };
}

module.exports = { getMonthly, monthLabel };
