/**
 * Statements to share with a borrower (client requirement R4, Step C): one loan, or every loan
 * of a borrower. The numbers are the loan screen's (same toLoanResponse) plus the loan's ledger
 * and what was received. Cancelled loans never appear in a borrower statement.
 */
const ApiError = require('../../utils/ApiError');
const Loan = require('../loans/loan.model');
const Borrower = require('../borrowers/borrower.model');
const Transaction = require('../transactions/transaction.model');
const loanRepository = require('../loans/loan.repository');
const { toLoanResponse } = require('../loans/loan.service');
const { todayInIndia } = require('../loans/loan.validation');
const { LOAN_STATUS } = require('../../constants/loan_status');
const { transactionView } = require('../payments/payment.service');

const { TRANSACTION_TYPE } = Transaction;
const toRupees = (paise) => paise / 100;
const asDate = (ymd) => new Date(`${ymd}T00:00:00Z`);

/** Money received on a loan (payments not undone), split by where it went. */
function receivedTotals(rows) {
  const t = { count: 0, amountPaise: 0, interestPaise: 0, principalPaise: 0, penaltyPaise: 0, chargesPaise: 0, discountPaise: 0 };
  for (const r of rows) {
    if (r.type !== TRANSACTION_TYPE.PAYMENT || r.reversedAt) continue;
    const a = r.allocation ?? {};
    t.count += 1;
    t.amountPaise += r.amountPaise;
    t.interestPaise += a.interestPaise ?? 0;
    t.principalPaise += a.principalPaise ?? 0;
    t.penaltyPaise += a.penaltyPaise ?? 0;
    t.chargesPaise += a.chargesPaise ?? 0;
    t.discountPaise += a.discountPaise ?? 0;
  }
  return {
    count: t.count,
    amount: toRupees(t.amountPaise),
    interest: toRupees(t.interestPaise),
    principal: toRupees(t.principalPaise),
    penalty: toRupees(t.penaltyPaise),
    charges: toRupees(t.chargesPaise),
    discount: toRupees(t.discountPaise),
  };
}

/** One loan's part of a statement: the loan, its ledger (oldest first) and what was received. */
async function loanPart(ownerId, loan, today) {
  const rows = await Transaction.find({
    ownerId,
    loanId: loan._id,
    type: { $ne: TRANSACTION_TYPE.PAYMENT_REVERSAL }, // an undone payment is shown as undone instead
  })
    .sort({ date: 1, _id: 1 })
    .lean();
  return {
    loan: toLoanResponse(loan, asDate(today)),
    transactions: rows.map((t) => ({ ...transactionView(t), canUndo: false })),
    received: receivedTotals(rows),
  };
}

/** GET /loans/:loanId/statement */
async function loanStatement(ownerId, loanId) {
  const loan = await loanRepository.findOne(ownerId, loanId);
  if (!loan) throw ApiError.notFound('Loan not found');
  const today = todayInIndia();
  return { asOf: today, ...(await loanPart(ownerId, loan, today)) };
}

const sum = (parts, pick) => Math.round(parts.reduce((t, p) => t + pick(p) * 100, 0)) / 100;

/**
 * GET /borrowers/:borrowerId/statement?scope=all|open — every loan of the borrower (a deleted
 * borrower too: their history stays), oldest first, with totals over all of them.
 */
async function borrowerStatement(ownerId, borrowerId, { scope = 'all' } = {}) {
  const borrower = await Borrower.findOne({ _id: borrowerId, ownerId }).lean();
  if (!borrower) throw ApiError.notFound('Borrower not found');
  const today = todayInIndia();
  const loans = await Loan.find({
    ownerId,
    borrowerId: borrower._id,
    status: scope === 'open' ? LOAN_STATUS.ACTIVE : { $ne: LOAN_STATUS.CANCELLED },
  })
    .sort({ startDate: 1, _id: 1 })
    .populate('borrowerId', 'name mobile')
    .lean();
  const parts = [];
  for (const loan of loans) parts.push(await loanPart(ownerId, loan, today));
  return {
    asOf: today,
    scope,
    borrower: { id: borrower._id.toString(), name: borrower.name, mobile: borrower.mobile },
    loans: parts,
    totals: {
      loans: parts.length,
      openLoans: parts.filter((p) => p.loan.status === LOAN_STATUS.ACTIVE).length,
      loanAmount: sum(parts, (p) => p.loan.principal),
      received: sum(parts, (p) => p.received.amount),
      totalLeft: sum(parts, (p) => p.loan.totalOutstanding),
      kishteLeft: sum(parts, (p) => p.loan.kishteLeft ?? 0),
      penaltyLeft: sum(parts, (p) => p.loan.penaltyLeft ?? 0),
      interestLeft: sum(parts, (p) => p.loan.interestSummary?.left ?? 0),
      lateAmount: sum(parts, (p) => p.loan.overdueAmount ?? 0),
    },
  };
}

module.exports = { loanStatement, borrowerStatement, receivedTotals };
