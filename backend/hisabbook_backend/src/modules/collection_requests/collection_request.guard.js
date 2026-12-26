const ApiError = require('../../utils/ApiError');
const CollectionRequest = require('./collection_request.model');

/**
 * Settling, cancelling or correcting a loan while an employee's collection waits for approval
 * would lose track of money already taken from the borrower. Apart from the service, so the
 * payment and loan services can use it.
 */
async function assertNothingWaiting(ownerId, loanId, session) {
  const r = await CollectionRequest.findOne({ ownerId, loanId, status: 'pending' })
    .sort({ _id: 1 }).session(session ?? null).lean();
  if (!r) return;
  const amount = `₹${(r.amountPaise / 100).toLocaleString('en-IN', { maximumFractionDigits: 2 })}`;
  throw ApiError.conflict(
    `${amount} collected by ${r.employeeName} (${r.receiptNo}) is waiting for approval on this loan. Approve or reject it first.`,
    { code: 'COLLECTION_WAITING' },
  );
}

/** The lender undid a payment: if it came from a collection, the employee sees that. */
const markUndone = (ownerId, paymentId, session) =>
  CollectionRequest.updateOne({ ownerId, paymentId }, { $set: { status: 'undone' } }, { session });

module.exports = { assertNothingWaiting, markUndone };
