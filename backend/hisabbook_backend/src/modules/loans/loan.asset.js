/**
 * What a loan is for (purpose) and the vehicle / asset it paid for (client requirement,
 * 11 Dec 2026; tracker LOAN_PURPOSE_ASSET_TRACKER.md).
 *
 * - All optional: old loans and quick loans have none and work exactly as before.
 * - The vehicle number often comes 1–2 months after the loan: a vehicle loan without it is
 *   "number pending" (never a made-up number) and can be filled in later.
 * - Editing these never touches money (amount, interest, kishte stay as saved — decision P8).
 * - Numbers are kept as typed (capitals, single spaces) and also "cleaned" (only A–Z / 0–9) so a
 *   search for "up32ab", "32-ab 12" or "UP 32 AB 1234" all find UP32AB1234.
 */
const { z } = require('zod');
const mongoose = require('mongoose');
const { assignedToField, dealerFieldsFromInput, dealerName, dealerKey } = require('./loan.dealer');

const PURPOSE = Object.freeze({
  E_RICKSHAW: 'e_rickshaw',
  BATTERY: 'battery',
  TWO_WHEELER: 'two_wheeler',
  SELF_FINANCE: 'self_finance',
  BUSINESS: 'business',
  MOBILE: 'mobile',
  OTHER: 'other',
});

/** Loans for a vehicle: without a vehicle number they are "number pending". */
const VEHICLE_PURPOSES = Object.freeze([PURPOSE.E_RICKSHAW, PURPOSE.TWO_WHEELER]);

/** "up 32-ab  1234" → "UP32AB1234" (what search compares). */
const cleanNumber = (text) => String(text ?? '').toUpperCase().replace(/[^A-Z0-9]/g, '');

/** "up 32-ab  1234" → "UP 32 AB 1234" (what is shown). */
const showNumber = (text) => String(text ?? '').trim().toUpperCase().replace(/[\s-]+/g, ' ');

const number = (label, min, max) =>
  z
    .string()
    .trim()
    .max(30, `${label} is too long`)
    .refine((v) => /^[A-Za-z0-9\s-]*$/.test(v), `${label}: use letters, numbers, spaces or - only`)
    .refine((v) => {
      const n = cleanNumber(v).length;
      return n >= min && n <= max;
    }, `${label} must have ${min}–${max} letters / numbers`);

const vehicleNumber = number('Vehicle number', 4, 15);
const chassisNumber = number('Chassis number', 5, 25);
const details = z.string().trim().max(200, 'Details are too long');
const purpose = z.enum(Object.values(PURPOSE), { error: 'Choose what the loan is for' });
const purposeOther = z.string().trim().max(40, 'Purpose is too long');

/** Part of a new loan's body (Give loan). */
const assetCreateFields = {
  // Dealer name; blank or missing = the lender's own loan (AK Finance).
  assignedTo: assignedToField.optional(),
  purpose: purpose.optional(),
  purposeOther: purposeOther.optional(),
  asset: z
    .object({
      vehicleNumber: vehicleNumber.optional(),
      chassisNumber: chassisNumber.optional(),
      details: details.optional(),
    })
    .optional(),
};

/** PATCH /loans/:loanId/asset — null clears a field. Only these fields; nothing about money. */
const assetPatchSchema = z
  .object({
    purpose: purpose.nullable().optional(),
    purposeOther: purposeOther.nullable().optional(),
    assignedTo: assignedToField.nullable().optional(), // null / blank = the lender's own loan
    vehicleNumber: vehicleNumber.nullable().optional(),
    chassisNumber: chassisNumber.nullable().optional(),
    details: details.nullable().optional(),
  })
  .refine((v) => Object.keys(v).length > 0, { message: 'Nothing to change' });

const blankToNull = (v) => (v === undefined || v === null || String(v).trim() === '' ? null : v);

/** Loan fields to save from a create body. */
function assetFieldsFromInput(input) {
  const out = { ...dealerFieldsFromInput(input) };
  if (input.purpose) out.purpose = input.purpose;
  if (input.purpose === PURPOSE.OTHER && blankToNull(input.purposeOther)) out.purposeOther = input.purposeOther.trim();
  const a = input.asset ?? {};
  const asset = {};
  if (blankToNull(a.vehicleNumber)) {
    asset.vehicleNumber = showNumber(a.vehicleNumber);
    asset.vehicleKey = cleanNumber(a.vehicleNumber);
  }
  if (blankToNull(a.chassisNumber)) {
    asset.chassisNumber = showNumber(a.chassisNumber);
    asset.chassisKey = cleanNumber(a.chassisNumber);
  }
  if (blankToNull(a.details)) asset.details = a.details.trim();
  if (Object.keys(asset).length) out.asset = asset;
  return out;
}

/** A vehicle loan, still open, with no vehicle number yet. */
const isNumberPending = (loan) =>
  VEHICLE_PURPOSES.includes(loan.purpose) && !loan.asset?.vehicleKey && loan.status === 'active';

/** What the API shows about purpose / asset. */
function assetResponse(loan) {
  const a = loan.asset ?? {};
  const hasAsset = a.vehicleNumber || a.chassisNumber || a.details;
  return {
    purpose: loan.purpose ?? null,
    purposeOther: loan.purposeOther ?? null,
    assignedTo: loan.assignedTo || null, // null = the lender's own loan
    asset: hasAsset
      ? { vehicleNumber: a.vehicleNumber ?? null, chassisNumber: a.chassisNumber ?? null, details: a.details ?? null }
      : null,
    numberPending: isNumberPending(loan),
  };
}

/** Newest first, for the loan page. */
const assetHistoryResponse = (loan) =>
  [...(loan.assetHistory ?? [])].reverse().map((h) => ({ at: h.at, changes: h.changes ?? [] }));

/** Mongo filter for "number pending" loans of an owner. */
const numberPendingFilter = () => ({
  status: 'active',
  purpose: { $in: VEHICLE_PURPOSES },
  $or: [{ 'asset.vehicleKey': { $exists: false } }, { 'asset.vehicleKey': null }, { 'asset.vehicleKey': '' }],
});

/** Mongo conditions matching a search text against the cleaned numbers (null if too short). */
function numberSearchConditions(text) {
  const key = cleanNumber(text);
  if (key.length < 2) return null;
  const pattern = new RegExp(key);
  return [{ 'asset.vehicleKey': pattern }, { 'asset.chassisKey': pattern }];
}

/**
 * Warnings (not errors — owner, 11 Dec 2026) when a vehicle / chassis number is already on
 * another open loan of the same lender.
 */
async function numberWarnings(Loan, ownerId, { vehicleKey, chassisKey }, exceptLoanId) {
  const checks = [
    ['vehicleKey', vehicleKey, 'VEHICLE_NUMBER_IN_USE', 'Vehicle number'],
    ['chassisKey', chassisKey, 'CHASSIS_NUMBER_IN_USE', 'Chassis number'],
  ];
  const warnings = [];
  for (const [field, key, code, label] of checks) {
    if (!key) continue;
    const filter = { ownerId, status: 'active', [`asset.${field}`]: key };
    if (exceptLoanId) filter._id = { $ne: new mongoose.Types.ObjectId(String(exceptLoanId)) };
    const other = await Loan.findOne(filter).populate('borrowerId', 'name').select('loanNumber borrowerId asset').lean();
    if (other) {
      const shown = field === 'vehicleKey' ? other.asset.vehicleNumber : other.asset.chassisNumber;
      warnings.push({
        code,
        message: `${label} ${shown} is already on ${other.loanNumber} of ${other.borrowerId?.name ?? 'another borrower'}.`,
        loanId: other._id.toString(),
        loanNumber: other.loanNumber,
      });
    }
  }
  return warnings;
}

/**
 * Apply a PATCH to a saved loan's purpose / asset. Returns { set, unset, changes } — only what
 * really changes. History values are the shown values.
 */
function assetPatch(loan, body) {
  const cur = {
    purpose: loan.purpose ?? null,
    purposeOther: loan.purposeOther ?? null,
    assignedTo: loan.assignedTo || null,
    vehicleNumber: loan.asset?.vehicleNumber ?? null,
    chassisNumber: loan.asset?.chassisNumber ?? null,
    details: loan.asset?.details ?? null,
  };
  const next = { ...cur };
  for (const k of Object.keys(cur)) {
    if (body[k] === undefined) continue;
    const v = blankToNull(body[k]);
    if (v === null) next[k] = null;
    else if (k === 'vehicleNumber' || k === 'chassisNumber') next[k] = showNumber(v);
    else if (k === 'assignedTo') next[k] = dealerName(v);
    else next[k] = String(v).trim();
  }
  if (next.purpose !== PURPOSE.OTHER) next.purposeOther = null;

  const changes = Object.keys(cur)
    .filter((k) => cur[k] !== next[k])
    .map((k) => ({ field: k, from: cur[k], to: next[k] }));

  const set = {};
  const unset = {};
  const put = (path, value) => {
    if (value === null) unset[path] = 1;
    else set[path] = value;
  };
  put('purpose', next.purpose);
  put('purposeOther', next.purposeOther);
  put('assignedTo', next.assignedTo);
  put('assignedToKey', next.assignedTo ? dealerKey(next.assignedTo) : null);
  put('asset.vehicleNumber', next.vehicleNumber);
  put('asset.vehicleKey', next.vehicleNumber ? cleanNumber(next.vehicleNumber) : null);
  put('asset.chassisNumber', next.chassisNumber);
  put('asset.chassisKey', next.chassisNumber ? cleanNumber(next.chassisNumber) : null);
  put('asset.details', next.details);
  return { set, unset, changes, next };
}

module.exports = {
  PURPOSE,
  VEHICLE_PURPOSES,
  cleanNumber,
  showNumber,
  assetCreateFields,
  assetPatchSchema,
  assetFieldsFromInput,
  assetResponse,
  assetHistoryResponse,
  isNumberPending,
  numberPendingFilter,
  numberSearchConditions,
  numberWarnings,
  assetPatch,
};
