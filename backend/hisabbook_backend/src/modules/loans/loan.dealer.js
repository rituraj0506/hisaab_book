/**
 * "Assigned to" on a loan (client requirement, 16 Dec 2026): the lender's own business (AK Finance)
 * or a dealer typed under Other (e.g. "Sharma Motors"). No dealer list is kept at entry (owner:
 * it would get too long); reports and the loans list can be filtered by the names already used.
 *
 * Stored: `assignedTo` (as typed, single spaces) and `assignedToKey` (lower case) so
 * "Sharma Motors " and "sharma  motors" filter together. No value = the lender's own loan.
 */
const { z } = require('zod');
const mongoose = require('mongoose');

/** Filter value for the lender's own loans (no dealer). */
const SELF = 'self';
const MAX_LENGTH = 60;

/** "  sharma   Motors " → "sharma Motors" (what is shown). */
const dealerName = (text) => String(text ?? '').trim().replace(/\s+/g, ' ');

/** "  Sharma   MOTORS " → "sharma motors" (what filters compare). */
const dealerKey = (text) => dealerName(text).toLowerCase();

/** Dealer name in a request; blank = the lender's own loan. */
const assignedToField = z.string().trim().max(MAX_LENGTH, `Dealer name: at most ${MAX_LENGTH} letters`);

/** Query value: "self" (own loans) or a dealer name. */
const assignedToQuery = z.string().trim().min(1).max(MAX_LENGTH);

/** Loan fields to save from a create body. */
function dealerFieldsFromInput(input) {
  const name = dealerName(input.assignedTo);
  return name ? { assignedTo: name, assignedToKey: dealerKey(name) } : {};
}

/** Mongo condition for loans assigned to `value` ("self" or a dealer name). */
function dealerCondition(value) {
  if (dealerKey(value) === SELF) {
    return { $or: [{ assignedToKey: { $exists: false } }, { assignedToKey: null }, { assignedToKey: '' }] };
  }
  return { assignedToKey: dealerKey(value) };
}

/**
 * Dealer names used on an owner's loans (cancelled ones too, so old reports can still be
 * filtered), one per key, the most recently used spelling, A–Z, with how many loans.
 */
async function dealersUsed(Loan, ownerId) {
  const rows = await Loan.aggregate([
    // aggregate() does not cast like find(): the owner id must be an ObjectId here.
    { $match: { ownerId: new mongoose.Types.ObjectId(String(ownerId)), assignedToKey: { $nin: [null, ''] } } },
    { $sort: { createdAt: -1 } },
    { $group: { _id: '$assignedToKey', name: { $first: '$assignedTo' }, loans: { $sum: 1 } } },
  ]);
  return rows
    .map((r) => ({ name: r.name, loans: r.loans }))
    .sort((a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
}

module.exports = {
  SELF,
  dealerName,
  dealerKey,
  assignedToField,
  assignedToQuery,
  dealerFieldsFromInput,
  dealerCondition,
  dealersUsed,
};
