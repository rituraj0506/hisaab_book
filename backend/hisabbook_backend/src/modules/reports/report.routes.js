const express = require('express');
const { z } = require('zod');
const { requireAuth } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const ApiResponse = require('../../utils/ApiResponse');
const { PERIOD, getKamai } = require('./kamai.service');
const { BUCKET_KEYS, getPar } = require('./par.service');
const { TYPE, AS_OF_TODAY, getStatement } = require('./statement.service');
const { getMonthly } = require('./monthly.service');
const { isValidDate, daysBetween } = require('../loans/engine');
const { assignedToQuery } = require('../loans/loan.dealer');

const kamaiQuery = z.object({
  period: z.enum(Object.values(PERIOD), { error: 'Choose month or year' }).default(PERIOD.MONTH),
  year: z.coerce.number().int().min(2000, 'Year is too old').max(2100, 'Year is too far').optional(),
});

const parQuery = z.object({
  bucket: z.enum(BUCKET_KEYS, { error: 'Unknown bucket' }).optional(),
  // Borrower name, mobile or loan number
  search: z.string().trim().max(100).optional(),
  // "self" = the lender's own loans, or a dealer name.
  assignedTo: assignedToQuery.optional(),
});

const monthlyQuery = z.object({
  month: z
    .string()
    .regex(/^\d{4}-(0[1-9]|1[0-2])$/, 'Month: use YYYY-MM')
    .refine((m) => m >= '2000-01' && m <= '2100-12', 'Month is out of range')
    .optional(),
});

const MAX_RANGE_DAYS = 366;
const day = (label) => z.string().refine(isValidDate, `${label}: use a real date, YYYY-MM-DD`);

const statementQuery = z
  .object({
    type: z.enum(Object.values(TYPE), { error: 'Choose expected, collection, lent, overdue, interest or penalty' }),
    from: day('From').optional(),
    to: day('To').optional(),
    // Interest / penalty reports: open loans only (default) or all (closed too).
    scope: z.enum(['open', 'all'], { error: 'Choose open or all' }).default('open'),
    // "self" = the lender's own loans, or a dealer name.
    assignedTo: assignedToQuery.optional(),
  })
  .superRefine((q, ctx) => {
    if (AS_OF_TODAY.has(q.type)) return; // as of today, no dates
    if (!q.from || !q.to) {
      ctx.addIssue({ code: 'custom', path: ['from'], message: 'Choose the from and to dates' });
      return;
    }
    if (q.from > q.to) ctx.addIssue({ code: 'custom', path: ['to'], message: 'To must be on or after From' });
    else if (daysBetween(q.from, q.to) > MAX_RANGE_DAYS) {
      ctx.addIssue({ code: 'custom', path: ['to'], message: 'Choose at most one year' });
    }
  });

const router = express.Router();

router.use(asyncHandler(requireAuth));

router.get(
  '/kamai',
  validate({ query: kamaiQuery }),
  asyncHandler(async (req, res) => {
    const kamai = await getKamai(req.user.id, req.valid.query);
    return ApiResponse.ok(res, { kamai });
  }),
);

router.get(
  '/par',
  validate({ query: parQuery }),
  asyncHandler(async (req, res) => {
    const par = await getPar(req.user.id, req.valid.query);
    return ApiResponse.ok(res, { par });
  }),
);

router.get(
  '/statement',
  validate({ query: statementQuery }),
  asyncHandler(async (req, res) => {
    const statement = await getStatement(req.user.id, req.valid.query);
    return ApiResponse.ok(res, { statement });
  }),
);

// Graphs page: one month's money in, split for the pie.
router.get(
  '/monthly',
  validate({ query: monthlyQuery }),
  asyncHandler(async (req, res) => {
    const monthly = await getMonthly(req.user.id, req.valid.query);
    return ApiResponse.ok(res, { monthly });
  }),
);

module.exports = router;
