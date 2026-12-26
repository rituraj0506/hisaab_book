const mongoose = require('mongoose');

// The ledger: every money movement of a loan. Entries are never edited; a wrong payment is
// undone by a new "payment_reversal" entry, and the original is marked reversed.
const TRANSACTION_TYPE = Object.freeze({
  DISBURSAL: 'disbursal', // loan given (payout)
  PAYMENT: 'payment',
  PAYMENT_REVERSAL: 'payment_reversal',
  PENALTY_ADDED: 'penalty_added', // by the lender, on top of the automatic penalty
  PENALTY_WAIVED: 'penalty_waived',
  LOAN_CANCELLED: 'loan_cancelled',
});

const PAYMENT_MODE = Object.freeze({ CASH: 'cash', UPI: 'upi', BANK: 'bank', OTHER: 'other' });

const paise = {
  type: Number,
  min: 0,
  default: 0,
  validate: { validator: Number.isSafeInteger, message: '{PATH} must be whole paise' },
};

const transactionSchema = new mongoose.Schema(
  {
    ownerId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    loanId: { type: mongoose.Schema.Types.ObjectId, ref: 'Loan', required: true },
    borrowerId: { type: mongoose.Schema.Types.ObjectId, ref: 'Borrower', required: true },
    type: { type: String, enum: Object.values(TRANSACTION_TYPE), required: true },
    date: { type: Date, required: true }, // the day the money moved (UTC midnight)
    amountPaise: { ...paise, required: true },
    mode: { type: String, enum: Object.values(PAYMENT_MODE), default: undefined },
    // Payments: receipt number "R-0001" (per owner, never reused) and what was left right after
    // it (rupee amounts in paise), so a receipt printed later shows the same numbers.
    receiptNo: { type: String, default: undefined },
    balanceAfter: { type: mongoose.Schema.Types.Mixed, default: undefined },
    // Payments: what the money was for — 'kisht', 'penalty' (owner, 6 Dec 2026) or 'settle'.
    purpose: { type: String, enum: ['kisht', 'penalty', 'settle'], default: undefined },
    note: { type: String, trim: true, maxlength: 200 },
    // Payments: the employee who collected it and their receipt ("C-0001"). Empty: the lender.
    collectedBy: {
      type: new mongoose.Schema(
        {
          employeeId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
          name: { type: String, required: true },
          receiptNo: { type: String, required: true },
        },
        { _id: false },
      ),
      default: undefined,
    },
    // Penalty entries: which kisht (none for byaj loans).
    kishtNo: { type: Number, default: undefined },

    // Where a payment went.
    allocation: {
      chargesPaise: paise,
      penaltyPaise: paise,
      interestPaise: paise,
      principalPaise: paise,
      // Settling early: interest let go (discount) and which kishte it came from.
      discountPaise: paise,
      discountKishte: {
        type: [new mongoose.Schema({ no: Number, interestPaise: paise }, { _id: false })],
        default: undefined,
      },
      kishte: {
        type: [
          new mongoose.Schema(
            { no: Number, penaltyPaise: paise, interestPaise: paise, principalPaise: paise },
            { _id: false },
          ),
        ],
        default: undefined,
      },
    },
    // Loan fields before this payment, so an undo puts them back exactly.
    before: { type: mongoose.Schema.Types.Mixed, default: undefined },

    // Undo
    reversesId: { type: mongoose.Schema.Types.ObjectId, ref: 'Transaction', default: undefined },
    reversedAt: { type: Date, default: null },
    reason: { type: String, trim: true, maxlength: 200 },

    // Same key again (double tap, retry) returns the first payment.
    idempotencyKey: { type: String, default: undefined },
  },
  { timestamps: true },
);

transactionSchema.index({ ownerId: 1, loanId: 1, _id: -1 });
transactionSchema.index({ ownerId: 1, date: -1 });
transactionSchema.index(
  { ownerId: 1, receiptNo: 1 },
  { unique: true, partialFilterExpression: { receiptNo: { $type: 'string' } } },
);
transactionSchema.index(
  { ownerId: 1, idempotencyKey: 1 },
  { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } },
);

const Transaction =
  mongoose.models.Transaction || mongoose.model('Transaction', transactionSchema);

module.exports = Transaction;
module.exports.TRANSACTION_TYPE = TRANSACTION_TYPE;
module.exports.PAYMENT_MODE = PAYMENT_MODE;
