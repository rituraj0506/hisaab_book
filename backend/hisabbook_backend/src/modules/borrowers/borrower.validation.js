const mongoose = require('mongoose');
const { z } = require('zod');
const { mobile } = require('../auth/auth.validation');

// ---------- Aadhaar: 12 digits, first digit 2-9, Verhoeff check digit ----------
const D = [
  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
  [1, 2, 3, 4, 0, 6, 7, 8, 9, 5],
  [2, 3, 4, 0, 1, 7, 8, 9, 5, 6],
  [3, 4, 0, 1, 2, 8, 9, 5, 6, 7],
  [4, 0, 1, 2, 3, 9, 5, 6, 7, 8],
  [5, 9, 8, 7, 6, 0, 4, 3, 2, 1],
  [6, 5, 9, 8, 7, 1, 0, 4, 3, 2],
  [7, 6, 5, 9, 8, 2, 1, 0, 4, 3],
  [8, 7, 6, 5, 9, 3, 2, 1, 0, 4],
  [9, 8, 7, 6, 5, 4, 3, 2, 1, 0],
];
const P = [
  [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
  [1, 5, 7, 6, 2, 8, 3, 0, 9, 4],
  [5, 8, 0, 3, 7, 9, 6, 1, 4, 2],
  [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
  [9, 4, 5, 3, 1, 2, 6, 8, 7, 0],
  [4, 2, 8, 6, 5, 7, 3, 9, 0, 1],
  [2, 7, 9, 3, 8, 0, 6, 4, 1, 5],
  [7, 0, 4, 6, 9, 1, 3, 2, 5, 8],
];
const INV = [0, 4, 3, 2, 1, 5, 6, 7, 8, 9];

function verhoeffValid(digits) {
  // Digits only; anything else is simply invalid (never a crash).
  if (typeof digits !== 'string' || !/^\d+$/.test(digits)) return false;
  let c = 0;
  const reversed = digits.split('').reverse();
  for (let i = 0; i < reversed.length; i += 1) {
    c = D[c][P[i % 8][Number(reversed[i])]];
  }
  return c === 0;
}

/** Check digit to append to an 11-digit number (used by tests to make valid numbers). */
function verhoeffCheckDigit(digits) {
  let c = 0;
  const reversed = digits.split('').reverse();
  for (let i = 0; i < reversed.length; i += 1) {
    c = D[c][P[(i + 1) % 8][Number(reversed[i])]];
  }
  return INV[c];
}

const aadhaar = z
  .string()
  .transform((v) => v.replace(/[\s-]/g, ''))
  .pipe(
    z
      .string()
      .regex(/^[2-9]\d{11}$/, 'Aadhaar must be 12 digits and cannot start with 0 or 1')
      .refine(verhoeffValid, 'This Aadhaar number is not valid'),
  );

// PAN: 5 letters, 4 digits, 1 letter; 4th letter is the holder type (P = person, C = company, ...).
const pan = z
  .string()
  .transform((v) => v.replace(/\s/g, '').toUpperCase())
  .pipe(z.string().regex(/^[A-Z]{3}[PCHFATBLJG][A-Z]\d{4}[A-Z]$/, 'Enter a valid PAN, e.g. ABCPE1234F'));

const optionalText = (max) => z.string().trim().max(max).optional();

const address = z.object({
  line: optionalText(200),
  landmark: optionalText(120),
  city: optionalText(80),
  district: optionalText(80),
  state: optionalText(80),
  pincode: z
    .string()
    .trim()
    .regex(/^[1-9]\d{5}$/, 'Pincode must be 6 digits')
    .optional(),
});

const objectId = (label) =>
  z.string().refine((v) => mongoose.isValidObjectId(v), `Invalid ${label}`);

const createBorrowerSchema = z.object({
  name: z.string({ error: 'Name is required' }).trim().min(2, 'Name is too short').max(100),
  mobile,
  aadhaar: aadhaar.optional(),
  pan: pan.optional(),
  address: address.optional(),
  notes: optionalText(500),
  // true = "this is a different person": skip the deleted-borrower mobile match.
  // (An Aadhaar / PAN match can never be skipped.)
  confirmNew: z.boolean().optional(),
});

// Added by an employee: no notes (those are the lender's own).
const staffBorrowerSchema = createBorrowerSchema.omit({ notes: true });

// Fields that can be changed. null removes an optional field (aadhaar, pan, address, notes).
const borrowerChanges = z.object({
  name: z.string().trim().min(2, 'Name is too short').max(100).optional(),
  mobile: mobile.optional(),
  aadhaar: aadhaar.nullable().optional(),
  pan: pan.nullable().optional(),
  address: address.nullable().optional(),
  notes: z.string().trim().max(500).nullable().optional(),
});

// PATCH: at least one field.
const updateBorrowerSchema = borrowerChanges.refine((v) => Object.keys(v).length > 0, {
  message: 'Nothing to update',
});

// Restore: changes are optional (e.g. a new mobile number after a year).
const restoreBorrowerSchema = borrowerChanges;

const borrowerIdParams = z.object({ borrowerId: objectId('borrower id') });

const listBorrowersQuery = z.object({
  search: z.string().trim().max(100).optional(),
  limit: z.coerce.number().int().min(1).max(50).default(20),
  cursor: objectId('cursor').optional(),
  // "deleted" lists borrowers that were deleted after having loans.
  status: z.enum(['active', 'deleted']).default('active'),
});

module.exports = {
  createBorrowerSchema,
  staffBorrowerSchema,
  updateBorrowerSchema,
  restoreBorrowerSchema,
  borrowerIdParams,
  listBorrowersQuery,
  objectId,
  verhoeffValid,
  verhoeffCheckDigit,
};
