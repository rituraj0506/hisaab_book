const mongoose = require('mongoose');

// Per-owner running number for payment receipts "R-0001", "R-0002" … (client requirement R5,
// 6 Dec 2026). Taken inside the payment's database transaction, so a retried or failed save
// never burns a number; an undone payment keeps its number (never reused).
const receiptCounterSchema = new mongoose.Schema({
  ownerId: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true, unique: true },
  seq: { type: Number, required: true, default: 0 },
  // Employees' collection receipts "C-0001" (collection_requests).
  collectionSeq: { type: Number, default: 0 },
});

module.exports =
  mongoose.models.ReceiptCounter || mongoose.model('ReceiptCounter', receiptCounterSchema);
