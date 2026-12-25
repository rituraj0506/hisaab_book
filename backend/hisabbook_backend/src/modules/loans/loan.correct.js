/**
 * PUT /loans/:loanId — correct a saved loan entered with a mistake (owner, 18 Dec 2026;
 * tracker LOAN_CORRECTION_TRACKER.md).
 *
 * Decision P8 still holds for every loan that money has touched: a loan can be corrected only
 * while its ledger has nothing but the money given (no payment — not even an undone one — and no
 * penalty added or waived by hand). Then nothing has been receipted or reported on it yet, so
 * rebuilding it from the form is safe.
 *
 * Same body, validation and maths as POST /loans. Kept: id, owner, borrower, created time,
 * idempotency key, history; the loan number unless a free new one is typed. The disbursal in the
 * ledger follows the new date and payout. Every changed item goes into the loan's history.
 */
const mongoose = require('mongoose');
const ApiError = require('../../utils/ApiError');
const { LOAN_STATUS } = require('../../constants/loan_status');
const Loan = require('./loan.model');
const Transaction = require('../transactions/transaction.model');
const loanRepository = require('./loan.repository');
const { buildLoanFields, toLoanResponse, formatDate, assertLoanTypeOffered } = require('./loan.service');
const { assetHistoryResponse, numberWarnings } = require('./loan.asset');
const { todayInIndia } = require('./loan.validation');
const { LOAN_KIND } = require('./engine');
const { assertNothingWaiting } = require('../collection_requests/collection_request.guard');

const { TRANSACTION_TYPE } = Transaction;
const HISTORY_LIMIT = 50;
/** Kept from the saved loan; everything else is rebuilt from the form. */
const KEEP = ['_id', 'ownerId', 'borrowerId', 'createdAt', 'idempotencyKey', 'idempotencyFingerprint', 'assetHistory'];

const rupees = (paise) =>
  `₹${new Intl.NumberFormat('en-IN', { maximumFractionDigits: 2 }).format((paise ?? 0) / 100)}`;
const day = (d) => (d ? formatDate(new Date(d)) : null);

/** "5% per month, flat" · "₹2,000 fixed" · "None". */
function interestText(l) {
  if (l.interestMode === 'none') return 'None';
  if (l.interestMode === 'amount') return `${rupees(l.interestAmountPaise)} fixed`;
  const per = { loan: 'on the loan amount', year: 'per year', month: 'per month', week: 'per week' }[l.ratePer] ?? l.ratePer;
  return `${(l.rateBps ?? 0) / 100}% ${per}, ${l.interestMethod ?? 'flat'}${l.upfrontInterest ? ', taken at payout' : ''}`;
}

/** What a person reads about a loan, item by item (strings or null), for the history. */
function summary(l) {
  const k = l.installments ?? [];
  return {
    loanNumber: l.loanNumber ?? null,
    principal: rupees(l.principalPaise),
    givenOn: day(l.startDate),
    interest: interestText(l),
    emis: k.length ? `${rupees(k[0].totalPaise)} × ${k.length}${l.frequency ? ` ${l.frequency}` : ''}` : null,
    firstDueOn: day(k[0]?.dueOn),
    lastDueOn: day(k[k.length - 1]?.dueOn),
    firstDueGraceDays: l.firstDueGraceDays ? `${l.firstDueGraceDays} days` : null,
    charges: (l.charges ?? []).length
      ? `${(l.charges ?? []).map((c) => `${c.name} ${rupees(c.amountPaise)}`).join(', ')} (${l.chargesCollection ?? 'deduct'})`
      : null,
    payout: rupees(l.payoutPaise ?? l.principalPaise),
    penalty: l.penaltyPaise ? `${rupees(l.penaltyPaise)} after ${l.penaltyGraceDays ?? 0} days` : null,
    note: l.note || null,
    assignedTo: l.assignedTo || null,
    purpose: l.purpose ?? null,
    purposeOther: l.purposeOther ?? null,
    vehicleNumber: l.asset?.vehicleNumber ?? null,
    chassisNumber: l.asset?.chassisNumber ?? null,
    details: l.asset?.details ?? null,
  };
}

function changesBetween(before, after) {
  const a = summary(before);
  const b = summary(after);
  return Object.keys(a)
    .filter((k) => a[k] !== b[k])
    .map((k) => ({ field: k, from: a[k], to: b[k] }));
}

async function correctLoan(ownerId, loanId, input) {
  assertLoanTypeOffered(input);
  if (input.kind === LOAN_KIND.BYAJ) {
    throw ApiError.badRequest('Byaj loans cannot be corrected. Cancel it and give a new loan.');
  }
  const fields = buildLoanFields(input); // checks the maths before anything is read or written

  let saved;
  const session = await mongoose.startSession();
  try {
    await session.withTransaction(async () => {
      const loan = await Loan.findOne({ _id: loanId, ownerId }).session(session).lean();
      if (!loan) throw ApiError.notFound('Loan not found');
      if (loan.status !== LOAN_STATUS.ACTIVE) {
        throw ApiError.conflict(`This loan is ${loan.status}, so it cannot be corrected.`, { code: 'LOAN_NOT_ACTIVE' });
      }
      if (!loan.kind || loan.kind === LOAN_KIND.BYAJ) {
        throw ApiError.conflict('Byaj loans cannot be corrected. Cancel it and give a new loan.', { code: 'LOAN_NOT_CORRECTABLE' });
      }
      if (String(input.borrowerId) !== String(loan.borrowerId)) {
        throw ApiError.badRequest('The borrower of a loan cannot be changed. Cancel it and give a new loan.');
      }
      await assertNothingWaiting(ownerId, loan._id, session);
      const activity = await Transaction.exists({
        ownerId,
        loanId: loan._id,
        type: { $ne: TRANSACTION_TYPE.DISBURSAL },
      }).session(session);
      if (activity) {
        throw ApiError.conflict(
          'This loan already has a payment or a penalty change, so it cannot be corrected. Settle or cancel it instead.',
          { code: 'LOAN_HAS_ACTIVITY' },
        );
      }

      const loanNumber = input.loanNumber || loan.loanNumber;
      if (loanNumber !== loan.loanNumber
        && (await Loan.exists({ ownerId, loanNumber, _id: { $ne: loan._id } }).session(session))) {
        throw ApiError.conflict(`${loanNumber} is already used. Choose another loan number.`, { code: 'LOAN_NUMBER_TAKEN' });
      }

      const next = { ...Object.fromEntries(KEEP.map((k) => [k, loan[k]])), ...fields, loanNumber };
      const changes = changesBetween(loan, next);
      if (!changes.length) return; // the same correction sent twice: nothing to do
      next.assetHistory = [...(loan.assetHistory ?? []), { at: new Date(), changes }].slice(-HISTORY_LIMIT);

      const res = await Loan.replaceOne({ _id: loan._id, ownerId, updatedAt: loan.updatedAt }, next, { session });
      if (res.matchedCount !== 1) {
        const err = new Error('Loan changed while saving');
        err.errorLabels = ['TransientTransactionError'];
        throw err;
      }
      await Transaction.updateOne(
        { ownerId, loanId: loan._id, type: TRANSACTION_TYPE.DISBURSAL },
        { $set: { date: next.startDate, amountPaise: next.payoutPaise ?? next.principalPaise } },
        { session },
      );
    });
  } finally {
    await session.endSession();
  }

  saved = await loanRepository.findOne(ownerId, loanId);
  const warnings = await numberWarnings(Loan, ownerId, saved.asset ?? {}, saved._id);
  const asOf = new Date(`${todayInIndia()}T00:00:00Z`);
  return { loan: { ...toLoanResponse(saved, asOf), assetHistory: assetHistoryResponse(saved) }, warnings };
}

module.exports = { correctLoan, summary };
