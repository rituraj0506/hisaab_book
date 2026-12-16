const { z } = require('zod');
const { objectId } = require('../borrowers/borrower.validation');
const { LOAN_STATUS, RATE_PERIOD, INTEREST_TYPE } = require('../../constants/loan_status');
const {
  LOAN_KIND,
  FREQUENCY,
  INTEREST_MODE,
  RATE_PER,
  METHOD,
  CHARGES_COLLECTION,
  MAX_COUNT,
} = require('./engine');
const { assetCreateFields } = require('./loan.asset');
const { assignedToQuery } = require('./loan.dealer');

const MAX_PRINCIPAL = 100000000; // ₹10 crore

const INDIA_DAY = new Intl.DateTimeFormat('en-CA', {
  timeZone: 'Asia/Kolkata',
  year: 'numeric',
  month: '2-digit',
  day: '2-digit',
});

/** The India date ("YYYY-MM-DD") of a moment in time, e.g. 7 Dec 20:30 UTC → "2026-12-08". */
function indiaDate(moment) {
  return INDIA_DAY.format(moment);
}

/** Today's date in India as "YYYY-MM-DD". */
function todayInIndia() {
  return indiaDate(new Date());
}

const hasAtMostTwoDecimals = (v) => Math.abs(Math.round(v * 100) - v * 100) < 1e-6;

// "YYYY-MM-DD" that is a real calendar date (no 31 Feb).
const dateOnly = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Use the date format YYYY-MM-DD')
  .refine((v) => {
    const d = new Date(`${v}T00:00:00Z`);
    return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === v;
  }, 'This date does not exist');

const loanDate = (label) =>
  dateOnly
    .refine((v) => v >= '2000-01-01', `${label} is too old`)
    .refine((v) => v <= todayInIndia(), `${label} cannot be in the future`);

/** Rupees, 0 or more, at most 2 decimals. */
const rupees = (label, { positive = false, max = MAX_PRINCIPAL } = {}) => {
  let s = z.number({ error: `${label} is required` });
  s = positive ? s.positive(`${label} must be more than 0`) : s.min(0, `${label} cannot be negative`);
  return s
    .max(max, `${label} is too large`)
    .refine(hasAtMostTwoDecimals, `${label} can have at most 2 decimals`);
};

const percent = (label, { positive = false } = {}) => {
  let s = z.number({ error: `${label} is required` });
  s = positive ? s.positive(`${label} must be more than 0`) : s.min(0, `${label} cannot be negative`);
  return s
    .max(100, `${label} must be 100% or less`)
    .refine(hasAtMostTwoDecimals, `${label} can have at most 2 decimals`);
};

const principal = rupees('Loan amount', { positive: true });
const note = z.string().trim().max(500).optional();

// Lender may type their own loan number; otherwise "Loan-<next>" is given.
const loanNumber = z
  .string()
  .trim()
  .min(1, 'Loan number is required')
  .max(20, 'Loan number is too long')
  .regex(/^[A-Za-z0-9][A-Za-z0-9 \-/]*$/, 'Use letters, numbers, - or / only')
  .optional();

const chargeSchema = z
  .object({
    name: z.string({ error: 'Charge name is required' }).trim().min(1, 'Charge name is required').max(40),
    amount: rupees('Charge').optional(),
    percent: percent('Charge').optional(),
  })
  .refine((c) => (c.amount === undefined) !== (c.percent === undefined), {
    message: 'Give the charge as an amount or a %, not both',
  });

const penaltySchema = z
  .object({
    amount: rupees('Penalty').default(0), // ₹ per missed kisht, added once (tracker 3.6)
    graceDays: z.number().int('Grace days must be a whole number').min(0).max(60).default(0),
  })
  .default({ amount: 0, graceDays: 0 });

const common = {
  principal,
  givenOn: loanDate('Loan date'),
  loanNumber,
  note,
  charges: z.array(chargeSchema).max(10, 'At most 10 charges').default([]),
  chargesCollection: z.enum(Object.values(CHARGES_COLLECTION)).default(CHARGES_COLLECTION.DEDUCT),
  penalty: penaltySchema,
  // What the loan is for + vehicle / chassis number (optional; the number may come later).
  ...assetCreateFields,
};

// EMI / one-time interest: a rate (on the loan or per year/month/week), a fixed ₹ amount, or none.
const interestSchema = z
  .object({
    mode: z.enum(Object.values(INTEREST_MODE)).default(INTEREST_MODE.RATE),
    method: z.enum(Object.values(METHOD)).default(METHOD.FLAT),
    ratePercent: percent('Interest rate').optional(),
    ratePer: z.enum(Object.values(RATE_PER)).optional(),
    amount: rupees('Interest amount').optional(),
  })
  .superRefine((v, ctx) => {
    if (v.mode === INTEREST_MODE.RATE) {
      if (v.ratePercent === undefined) {
        ctx.addIssue({ code: 'custom', path: ['ratePercent'], message: 'Interest rate is required' });
      }
      if (v.ratePer === undefined) {
        ctx.addIssue({ code: 'custom', path: ['ratePer'], message: 'Choose on loan amount, per year, month or week' });
      }
    }
    if (v.mode === INTEREST_MODE.AMOUNT && v.amount === undefined) {
      ctx.addIssue({ code: 'custom', path: ['amount'], message: 'Interest amount is required' });
    }
  });

const maxKishte = Math.max(...Object.values(MAX_COUNT));

const emiTerms = z.object({
  count: z
    .number({ error: 'Number of EMIs is required' })
    .int('Number of EMIs must be a whole number')
    .min(1, 'At least 1 EMI')
    .max(maxKishte, `At most ${maxKishte} EMIs`),
  frequency: z.enum(Object.values(FREQUENCY), { error: 'Choose daily, weekly or monthly' }),
  weekdays: z.array(z.number().int().min(0).max(6)).max(7).optional(),
  firstDueOn: dateOnly.optional(),
  // First EMI later than usual: true = no interest for the extra days (EMI stays as usual).
  firstDueGrace: z.boolean().optional(),
});

const byajInterest = z.object({
  ratePercent: percent('Interest rate', { positive: true }),
  ratePer: z.enum([RATE_PERIOD.MONTH, RATE_PERIOD.YEAR]).default(RATE_PERIOD.MONTH),
  method: z.enum(Object.values(METHOD)).default(METHOD.REDUCING),
});

/** Loan bodies. `borrower` is required for create and optional for preview. */
function loanVariants(borrower) {
  return [
    z.object({
      kind: z.literal(LOAN_KIND.EMI),
      borrowerId: borrower,
      ...common,
      interest: interestSchema,
      upfrontInterest: z.boolean().default(false),
      emi: emiTerms,
    }),
    z.object({
      kind: z.literal(LOAN_KIND.ONE_TIME),
      borrowerId: borrower,
      ...common,
      interest: interestSchema,
      upfrontInterest: z.boolean().default(false),
      dueOn: dateOnly,
    }),
    z.object({
      kind: z.literal(LOAN_KIND.BYAJ),
      borrowerId: borrower,
      ...common,
      interest: byajInterest,
    }),
    // Older app versions send a byaj loan without "kind" (startDate, ratePercent …).
    z.object({
      kind: z.literal('legacy'),
      borrowerId: borrower,
      principal,
      ratePercent: percent('Interest rate', { positive: true }),
      ratePeriod: z.enum(Object.values(RATE_PERIOD)).default(RATE_PERIOD.MONTH),
      interestType: z.enum(Object.values(INTEREST_TYPE)).default(INTEREST_TYPE.REDUCING),
      startDate: loanDate('Start date'),
      note,
    }),
  ];
}

const tagLegacy = (body) =>
  body && typeof body === 'object' && body.kind === undefined ? { ...body, kind: 'legacy' } : body;

const loanBody = (borrower) =>
  z.preprocess(
    tagLegacy,
    z.discriminatedUnion('kind', loanVariants(borrower), {
      error: 'Choose the loan type: emi, one_time or byaj',
    }),
  );

const createLoanSchema = loanBody(objectId('borrower id'));
const previewLoanSchema = loanBody(objectId('borrower id').optional());

const loanIdParams = z.object({ loanId: objectId('loan id') });

const loanDetailsQuery = z.object({
  // See the balance on another date, e.g. ?asOf=2027-11-01. Defaults to today (India).
  asOf: dateOnly.optional(),
});

const listLoansQuery = z.object({
  status: z.enum(Object.values(LOAN_STATUS)).optional(),
  borrowerId: objectId('borrower id').optional(),
  // Borrower name, mobile or loan number
  search: z.string().trim().max(100).optional(),
  limit: z.coerce.number().int().min(1).max(50).default(20),
  cursor: objectId('cursor').optional(),
  // Only open vehicle loans still waiting for their vehicle number.
  numberPending: z.enum(['true'], { error: 'numberPending can only be true' }).optional(),
  // "self" = the lender's own loans, or a dealer name (any case / spacing).
  assignedTo: assignedToQuery.optional(),
});

// Sent by the app as a header so a double tap or a retry never makes two loans.
const idempotencyKey = z
  .string()
  .trim()
  .min(8, 'Idempotency-Key is too short')
  .max(100, 'Idempotency-Key is too long')
  .optional();

module.exports = {
  createLoanSchema,
  previewLoanSchema,
  loanIdParams,
  loanDetailsQuery,
  listLoansQuery,
  idempotencyKey,
  todayInIndia,
  indiaDate,
  MAX_PRINCIPAL,
};
