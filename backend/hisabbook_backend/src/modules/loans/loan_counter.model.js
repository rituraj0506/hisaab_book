const mongoose = require('mongoose');

// Per-owner running number for "Loan-1", "Loan-2" … (incremented atomically).
const loanCounterSchema = new mongoose.Schema({
  ownerId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, unique: true },
  seq: { type: Number, required: true, default: 0 },
});

module.exports = mongoose.models.LoanCounter || mongoose.model('LoanCounter', loanCounterSchema);
