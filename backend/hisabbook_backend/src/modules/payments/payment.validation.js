const { z } = require('zod');
const { objectId } = require('../borrowers/borrower.validation');
const { todayInIndia, MAX_PRINCIPAL } = require('../loans/loan.validation');
const { PAYMENT_MODE } = require('../transactions/transaction.model');

const hasAtMostTwoDecimals = (v) => Math.abs(Math.round(v * 100) - v * 100) < 1e-6;

const amount = z
  .number({ error: 'Amount is required' })
  .positive('Amount must be more than 0')
  .max(MAX_PRINCIPAL * 3, 'Amount is too large')
  .refine(hasAtMostTwoDecimals, 'Amount can have at most 2 decimals');

// The day the money came in: a real date, not in the future (checks against the loan
// date and the last payment happen in the service).
const paymentDate = z
  .string()
  .regex(/^\d{4}-\d{2}-\d{2}$/, 'Use the date format YYYY-MM-DD')
  .refine((v) => {
    const d = new Date(`${v}T00:00:00Z`);
    return !Number.isNaN(d.getTime()) && d.toISOString().slice(0, 10) === v;
  }, 'This date does not exist')
  .refine((v) => v <= todayInIndia(), 'Payment date cannot be in the future');

// What the money is for (owner, 6 Dec 2026): the kisht (default) or only penalty.
const purpose = z.enum(['kisht', 'penalty'], { error: 'Choose kisht or penalty' }).default('kisht');

const previewPaymentSchema = z.object({
  amount,
  date: paymentDate.default(() => todayInIndia()),
  purpose,
});

const collectPaymentSchema = z.object({
  amount,
  date: paymentDate.default(() => todayInIndia()),
  mode: z.enum(Object.values(PAYMENT_MODE), { error: 'Choose cash, UPI, bank or other' }),
  note: z.string().trim().max(200, 'Note is too long').optional(),
  purpose,
});

const undoPaymentSchema = z.object({
  reason: z
    .string({ error: 'Say why this payment is being undone' })
    .trim()
    .min(3, 'Say why this payment is being undone')
    .max(200, 'Reason is too long'),
});

// Lender adds penalty or waives some/all of it (always with a reason).
const penaltySchema = z.object({
  action: z.enum(['add', 'waive'], { error: 'Choose add or waive' }),
  amount,
  kishtNo: z.number().int().min(1).optional(), // EMI / one-time loans
  reason: z
    .string({ error: 'Say why' })
    .trim()
    .min(3, 'Say why')
    .max(200, 'Reason is too long'),
});

// Settle early: the discount on interest still left (0 = none); the amount is worked out.
const settleSchema = z.object({
  date: paymentDate.default(() => todayInIndia()),
  discount: z
    .number()
    .min(0, 'Discount cannot be negative')
    .refine(hasAtMostTwoDecimals, 'Discount can have at most 2 decimals')
    .default(0),
  mode: z.enum(Object.values(PAYMENT_MODE), { error: 'Choose cash, UPI, bank or other' }),
  note: z.string().trim().max(200, 'Note is too long').optional(),
});

const settlementQuery = z.object({ date: paymentDate.default(() => todayInIndia()) });

const cancelSchema = z.object({
  reason: z
    .string({ error: 'Say why this loan is being cancelled' })
    .trim()
    .min(3, 'Say why this loan is being cancelled')
    .max(200, 'Reason is too long'),
});

const loanIdParams = z.object({ loanId: objectId('loan id') });
const paymentParams = z.object({ loanId: objectId('loan id'), paymentId: objectId('payment id') });

module.exports = {
  previewPaymentSchema,
  collectPaymentSchema,
  undoPaymentSchema,
  penaltySchema,
  settleSchema,
  settlementQuery,
  cancelSchema,
  loanIdParams,
  paymentParams,
};
