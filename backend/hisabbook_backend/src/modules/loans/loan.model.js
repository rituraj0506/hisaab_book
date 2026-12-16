const mongoose = require('mongoose');
const { LOAN_STATUS, RATE_PERIOD, INTEREST_TYPE } = require('../../constants/loan_status');
const {
  LOAN_KIND,
  FREQUENCY,
  INTEREST_MODE,
  RATE_PER,
  METHOD,
  CHARGES_COLLECTION,
} = require('./engine');

const paise = {
  type: Number,
  required: true,
  min: 0,
  validate: { validator: Number.isSafeInteger, message: '{PATH} must be whole paise' },
};
const optionalPaise = { ...paise, required: false, default: 0 };

const isByaj = function isByaj() {
  return (this.kind ?? LOAN_KIND.BYAJ) === LOAN_KIND.BYAJ;
};

// One kisht of an EMI / one-time loan. The schedule is saved when the loan is made, so a later
// code change never silently changes an old loan. Paid amounts are filled in by payments (step 4).
const installmentSchema = new mongoose.Schema(
  {
    no: { type: Number, required: true },
    dueOn: { type: Date, required: true }, // UTC midnight of the India due date
    principalPaise: paise,
    interestPaise: paise,
    totalPaise: paise,
    principalPaidPaise: optionalPaise,
    interestPaidPaise: optionalPaise,
    // Extra penalty the lender added by hand. The automatic penalty (loan rule) is not stored:
    // it is worked out from dueOn, clearedOn and the rule (engine/penalty.js).
    penaltyPaise: optionalPaise,
    penaltyPaidPaise: optionalPaise,
    penaltyWaivedPaise: optionalPaise,
    // Interest let go when the loan was settled early with a discount (P7).
    interestWaivedPaise: optionalPaise,
    // Day principal + interest of this kisht were fully paid (null = not yet).
    clearedOn: { type: Date, default: null },
  },
  { _id: false },
);

const chargeSchema = new mongoose.Schema(
  {
    name: { type: String, required: true, trim: true, maxlength: 40 },
    amountPaise: paise,
    percentBps: { type: Number, default: null }, // what the lender typed, if a %
  },
  { _id: false },
);

const loanSchema = new mongoose.Schema(
  {
    // Set from the logged-in user only, never from the request body.
    ownerId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    borrowerId: { type: mongoose.Schema.Types.ObjectId, ref: 'Borrower', required: true },
    loanNumber: { type: String, required: true }, // "Loan-12", unique per owner
    // Loans made before EMI support have no kind; they are byaj loans.
    kind: { type: String, enum: Object.values(LOAN_KIND), default: LOAN_KIND.BYAJ },

    // All money in integer paise (₹50,000 = 5000000). Never floats.
    principalPaise: paise, // amount given
    startDate: { type: Date, required: true }, // loan date, UTC midnight

    // --- Interest terms -------------------------------------------------------------------
    // Rate in basis points of a percent: 2% = 200, 1.5% = 150.
    rateBps: {
      type: Number,
      min: 0,
      validate: Number.isSafeInteger,
      required: isByaj,
    },
    // Byaj loans: rate per month/year, on remaining (reducing) or original (flat) principal.
    ratePeriod: { type: String, enum: Object.values(RATE_PERIOD), required: isByaj },
    interestType: { type: String, enum: Object.values(INTEREST_TYPE), required: isByaj },
    // EMI / one-time loans
    interestMode: { type: String, enum: Object.values(INTEREST_MODE) },
    interestMethod: { type: String, enum: Object.values(METHOD) },
    ratePer: { type: String, enum: Object.values(RATE_PER) },
    interestAmountPaise: { type: Number, default: null }, // when interest is a fixed ₹ amount
    upfrontInterest: { type: Boolean, default: false },

    // --- Repayment (EMI / one-time) -------------------------------------------------------
    frequency: { type: String, enum: Object.values(FREQUENCY) },
    weekdays: { type: [Number], default: undefined }, // daily kishte: 0 = Sunday … 6 = Saturday
    installments: { type: [installmentSchema], default: undefined },
    interestTotalPaise: optionalPaise, // total interest of the loan
    upfrontInterestPaise: optionalPaise,
    installmentsTotalPaise: optionalPaise,
    // First EMI moved later without interest for the extra days (owner, 16 Dec 2026).
    firstDueGraceDays: { type: Number, min: 0 },

    // --- Charges and payout --------------------------------------------------------------
    charges: { type: [chargeSchema], default: [] },
    chargesCollection: {
      type: String,
      enum: Object.values(CHARGES_COLLECTION),
      default: CHARGES_COLLECTION.DEDUCT,
    },
    chargesPaise: optionalPaise,
    pendingChargesPaise: optionalPaise, // charges to collect separately, not yet paid
    payoutPaise: { ...paise, required: false }, // cash the borrower got in hand

    // --- Penalty rule (₹ per missed kisht, once; tracker 3.6) ------------------------------
    penaltyPaise: optionalPaise,
    penaltyGraceDays: { type: Number, min: 0, max: 60, default: 0 },

    status: { type: String, enum: Object.values(LOAN_STATUS), default: LOAN_STATUS.ACTIVE },
    // Byaj running balances. Payments (step 4) update these together with a ledger entry.
    principalOutstandingPaise: paise,
    interestUnpaidPaise: { ...paise, default: 0 }, // interest counted up to interestAccruedTill, not yet paid
    interestAccruedTill: { type: Date, required: isByaj },
    // Byaj loans: all byaj ever paid, and principal after each principal payment. Byaj owed on
    // any date = byaj counted through these principal changes − byaj paid (engine/byaj.js).
    interestPaidTotalPaise: optionalPaise,
    principalHistory: {
      type: [
        new mongoose.Schema(
          { on: { type: Date, required: true }, outstandingPaise: paise },
          { _id: false },
        ),
      ],
      default: undefined,
    },
    // Byaj loans: all byaj paid so far after each payment (to know what was paid by a date).
    interestPaidLog: {
      type: [
        new mongoose.Schema(
          { on: { type: Date, required: true }, totalPaise: paise },
          { _id: false },
        ),
      ],
      default: undefined,
    },
    // Byaj loans: penalty added by hand, paid and waived (the automatic part is worked out).
    byajPenaltyExtraPaise: optionalPaise,
    byajPenaltyPaidPaise: optionalPaise,
    byajPenaltyWaivedPaise: optionalPaise,
    // Byaj loans: byaj let go when settled early with a discount (P7).
    byajInterestWaivedPaise: optionalPaise,
    // Date of the latest payment; a new payment cannot be dated before it.
    lastPaymentOn: { type: Date, default: null },

    note: { type: String, trim: true, maxlength: 500 },
    // What the loan is for, and the vehicle / asset it paid for (loan.asset.js). All optional;
    // the vehicle number may come months later. Changing these never touches money.
    purpose: { type: String, default: undefined },
    purposeOther: { type: String, trim: true, maxlength: 40 },
    // Assigned to (owner, 16 Dec 2026): a dealer's name, or nothing for the lender's own loan.
    assignedTo: { type: String, trim: true, maxlength: 60 },
    assignedToKey: { type: String }, // lower case, for filters (loan.dealer.js)
    asset: {
      type: new mongoose.Schema(
        {
          vehicleNumber: { type: String, trim: true }, // as shown, e.g. "UP 32 AB 1234"
          vehicleKey: { type: String }, // cleaned for search, e.g. "UP32AB1234"
          chassisNumber: { type: String, trim: true },
          chassisKey: { type: String },
          details: { type: String, trim: true, maxlength: 200 },
        },
        { _id: false },
      ),
      default: undefined,
    },
    // Changes to purpose / asset after the loan was saved (who changed what, when). Newest last.
    assetHistory: {
      type: [
        new mongoose.Schema(
          {
            at: { type: Date, required: true },
            changes: {
              type: [new mongoose.Schema({ field: String, from: String, to: String }, { _id: false })],
              default: [],
            },
          },
          { _id: false },
        ),
      ],
      default: undefined,
    },
    closedAt: { type: Date, default: null },
    cancelledAt: { type: Date, default: null },
    cancelReason: { type: String, trim: true, maxlength: 200 },
    // Same key from the app twice (double tap, retry) returns the first loan instead of a second.
    idempotencyKey: { type: String, default: undefined },
    // Hash of the loan details sent with that key: the same key with other details is refused (BUG-8).
    idempotencyFingerprint: { type: String, default: undefined },
  },
  { timestamps: true },
);

loanSchema.index({ ownerId: 1, _id: -1 });
loanSchema.index({ ownerId: 1, status: 1, _id: -1 });
loanSchema.index({ ownerId: 1, borrowerId: 1, status: 1 });
loanSchema.index({ ownerId: 1, loanNumber: 1 }, { unique: true });
// Search and "same number" warnings by vehicle / chassis number.
loanSchema.index({ ownerId: 1, 'asset.vehicleKey': 1 }, { partialFilterExpression: { 'asset.vehicleKey': { $type: 'string' } } });
loanSchema.index({ ownerId: 1, assignedToKey: 1 }, { partialFilterExpression: { assignedToKey: { $type: 'string' } } });
loanSchema.index({ ownerId: 1, 'asset.chassisKey': 1 }, { partialFilterExpression: { 'asset.chassisKey': { $type: 'string' } } });
loanSchema.index(
  { ownerId: 1, idempotencyKey: 1 },
  { unique: true, partialFilterExpression: { idempotencyKey: { $type: 'string' } } },
);

module.exports = mongoose.models.Loan || mongoose.model('Loan', loanSchema);
