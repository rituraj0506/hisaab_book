/**
 * Home screen numbers (tracker step 8), all from real data and the same maths as the loan and
 * collections screens: loan book, open loans, borrowers, due today / late / next 7 days,
 * money in (today, this month), money given this month, latest loans.
 */
const Loan = require('../loans/loan.model');
const Borrower = require('../borrowers/borrower.model');
const Transaction = require('../transactions/transaction.model');
const { LOAN_STATUS } = require('../../constants/loan_status');
const { todayInIndia } = require('../loans/loan.validation');
const { toLoanResponse } = require('../loans/loan.service');
const { addDays } = require('../loans/engine');
const { VIEW, openLoanRows, viewTotal, ledgerTotal } = require('../collections/collection.service');

const { waitingTotal } = require('../collection_requests/collection_request.service');

const UPCOMING_DAYS = 7;
const RECENT_LOANS = 5;

const toPaise = (rupees) => Math.round(rupees * 100);
const toRupees = (paise) => paise / 100;

async function getDashboard(ownerId) {
  const today = todayInIndia();
  const monthStart = `${today.slice(0, 8)}01`;
  const rows = await openLoanRows(ownerId, today, addDays(today, UPCOMING_DAYS));

  // Loan book = everything still owed on open loans; principal is the part of it lent out.
  let totalPaise = 0;
  let principalPaise = 0;
  for (const r of rows) {
    totalPaise += toPaise(r.loan.totalOutstanding);
    principalPaise += toPaise(r.loan.principalOutstanding);
  }
  const borrowersWithLoans = new Set(rows.map((r) => r.loan.borrower?.id).filter(Boolean));

  const cancelledIds = (await Loan.find({ ownerId, status: LOAN_STATUS.CANCELLED }).select('_id').lean())
    .map((l) => l._id);
  const [borrowerCount, collectedToday, collectedThisMonth, givenThisMonth, recent, collectionsWaiting] = await Promise.all([
    Borrower.countDocuments({ ownerId, archivedAt: null }),
    ledgerTotal(ownerId, Transaction.TRANSACTION_TYPE.PAYMENT, today, today),
    ledgerTotal(ownerId, Transaction.TRANSACTION_TYPE.PAYMENT, monthStart, today),
    // Money given out: cancelled loans were never really given (edge case 30).
    ledgerTotal(ownerId, Transaction.TRANSACTION_TYPE.DISBURSAL, monthStart, today, {
      excludeLoanIds: cancelledIds,
    }),
    Loan.find({ ownerId }).sort({ _id: -1 }).limit(RECENT_LOANS).populate('borrowerId', 'name mobile').lean(),
    waitingTotal(ownerId),
  ]);
  const numberPending = rows.filter((r) => r.loan.numberPending).length;

  return {
    asOf: today,
    loanBook: {
      total: toRupees(totalPaise),
      principal: toRupees(principalPaise),
      // interest / byaj still to come, penalty and pending charges
      interest: toRupees(totalPaise - principalPaise),
    },
    activeLoans: rows.length,
    borrowers: { total: borrowerCount, withOpenLoans: borrowersWithLoans.size },
    dueToday: viewTotal(rows, VIEW.TODAY),
    overdue: viewTotal(rows, VIEW.OVERDUE),
    upcoming: { ...viewTotal(rows, VIEW.UPCOMING), days: UPCOMING_DAYS },
    collectedToday,
    collectedThisMonth,
    givenThisMonth,
    // Employees' collections waiting for approval (in none of the numbers above).
    collectionsWaiting,
    // Open vehicle loans still waiting for their vehicle number.
    numberPending,
    recentLoans: recent.map((l) =>
      toLoanResponse(l, new Date(`${today}T00:00:00Z`), { withInstallments: false })),
  };
}

module.exports = { getDashboard, UPCOMING_DAYS };
