const mongoose = require('mongoose');
const { PAYMENT_MODE } = require('../transactions/transaction.model');

// Money an employee says they collected (EMPLOYEE_PANEL_TRACKER.md, Feature 4). It changes
// nothing on the loan until the lender approves it; then a payment is saved for it.
// Never edited: a mistake is cancelled (by the employee, while pending) or rejected.
const REQUEST_STATUS = Object.freeze({
  PENDING: 'pending',
  APPROVED: 'approved',
  REJECTED: 'rejected',
  CANCELLED: 'cancelled',
  UNDONE: 'undone', // approved, then the lender undid the payment
});

const id = (ref) => ({ type: mongoose.Schema.Types.ObjectId, ref, required: true });

const collectionRequestSchema = new mongoose.Schema(
  {
    ownerId: id('User'), // the lender
    employeeId: id('User'),
    borrowerId: id('Borrower'),
    loanId: id('Loan'),
    // As they were on the day, so a receipt opened later says the same.
    employeeName: { type: String, required: true },
    borrowerName: { type: String, required: true },
    borrowerMobile: { type: String, required: true },
    loanNumber: { type: String, required: true },
    loanKind: { type: String, required: true },

    receiptNo: { type: String, required: true }, // "C-0001" (per lender, never reused)
    amountPaise: {
      type: Number,
      required: true,
      min: 1,
      validate: { validator: Number.isSafeInteger, message: '{PATH} must be whole paise' },
    },
    date: { type: Date, required: true }, // the day the money was collected (UTC midnight)
    mode: { type: String, enum: Object.values(PAYMENT_MODE), required: true },
    purpose: { type: String, enum: ['kisht', 'penalty'], required: true },
    note: { type: String, trim: true, maxlength: 200 },

    status: { type: String, enum: Object.values(REQUEST_STATUS), default: REQUEST_STATUS.PENDING },
    reason: { type: String, trim: true, maxlength: 200 }, // why it was rejected
    decidedAt: { type: Date, default: null },
    paymentId: { type: mongoose.Schema.Types.ObjectId, ref: 'Transaction', default: null },

    // Same key again (double tap, retry) returns the first request.
    idempotencyKey: { type: String, default: undefined },
  },
  { timestamps: true, collection: 'collection_requests' },
);

collectionRequestSchema.index({ employeeId: 1, _id: -1 });
collectionRequestSchema.index({ ownerId: 1, status: 1, _id: -1 });
collectionRequestSchema.index({ loanId: 1, status: 1 });
collectionRequestSchema.index({ ownerId: 1, receiptNo: 1 }, { unique: true });
collectionRequestSchema.index(
  { employeeId: 1, idempotencyKey: 1 },
  { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } },
);

module.exports =
  mongoose.models.CollectionRequest || mongoose.model('CollectionRequest', collectionRequestSchema);
module.exports.REQUEST_STATUS = REQUEST_STATUS;
