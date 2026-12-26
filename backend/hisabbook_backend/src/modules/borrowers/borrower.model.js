const mongoose = require('mongoose');

const addressSchema = new mongoose.Schema(
  {
    line: { type: String, trim: true, maxlength: 200 }, // house / street / village
    landmark: { type: String, trim: true, maxlength: 120 }, // e.g. near Shiv Mandir
    city: { type: String, trim: true, maxlength: 80 }, // city, town or village
    district: { type: String, trim: true, maxlength: 80 },
    state: { type: String, trim: true, maxlength: 80 },
    pincode: { type: String, trim: true },
  },
  { _id: false },
);

// One changed field. Aadhaar / PAN values are stored masked (last 4 only).
const changeSchema = new mongoose.Schema(
  {
    field: { type: String, required: true }, // e.g. "name", "address.city"
    from: { type: String, default: null },
    to: { type: String, default: null },
  },
  { _id: false },
);

// What happened to the borrower and when, for disputes later.
const historySchema = new mongoose.Schema(
  {
    at: { type: Date, default: Date.now },
    action: { type: String, enum: ['updated', 'deleted', 'restored'], required: true },
    changes: { type: [changeSchema], default: [] },
  },
  { _id: false },
);

const borrowerSchema = new mongoose.Schema(
  {
    // Set from the logged-in user only, never from the request body.
    ownerId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
    name: { type: String, required: true, trim: true, maxlength: 100 },
    mobile: { type: String, required: true, trim: true },
    // Stored as plain text (decision 30 Nov 2026, see tracker). 12 digits, no spaces.
    aadhaar: { type: String, trim: true },
    // Uppercase, e.g. ABCDE1234F.
    pan: { type: String, trim: true, uppercase: true },
    address: { type: addressSchema, default: undefined },
    notes: { type: String, trim: true, maxlength: 500 },
    // The employee who collects from this borrower (all their loans); none = nobody yet.
    // Not the loan's "Assigned to", which is the dealer.
    collectorId: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    // The employee who added them; none = the lender did. Never changes.
    addedBy: { type: mongoose.Schema.Types.ObjectId, ref: 'User' },
    // Set when the borrower is deleted after having loans: hidden, not erased,
    // so old loans keep their history and the borrower can be restored.
    archivedAt: { type: Date, default: null },
    // Goes up by one each time a loan is made for this borrower. Delete only goes through
    // if it is unchanged since delete checked "no active loans", so a loan made at the
    // same moment is never left without its borrower (BUG-5). Missing on older records.
    loanSeq: { type: Number },
    // Newest last; capped at HISTORY_LIMIT entries.
    history: { type: [historySchema], default: [] },
  },
  { timestamps: true },
);

borrowerSchema.statics.HISTORY_LIMIT = 50;

// Newest-first listing per owner, with cursor pagination on _id.
borrowerSchema.index({ ownerId: 1, _id: -1 });
borrowerSchema.index({ ownerId: 1, mobile: 1 });
borrowerSchema.index({ ownerId: 1, collectorId: 1 });
// One Aadhaar / PAN per borrower within one owner's book.
borrowerSchema.index(
  { ownerId: 1, aadhaar: 1 },
  { unique: true, partialFilterExpression: { aadhaar: { $type: 'string' } } },
);
borrowerSchema.index(
  { ownerId: 1, pan: 1 },
  { unique: true, partialFilterExpression: { pan: { $type: 'string' } } },
);

module.exports = mongoose.models.Borrower || mongoose.model('Borrower', borrowerSchema);
