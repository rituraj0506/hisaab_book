const express = require('express');
const { z } = require('zod');
const { requireAuth, requireOwner } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const ApiResponse = require('../../utils/ApiResponse');
const { PERIOD, getKamai } = require('./kamai.service');
const { BUCKET_KEYS, getPar } = require('./par.service');
const { TYPE, getStatement } = require('./statement.service');
const { day, checkRange, statementQueryFor } = require('./report.validation');
const { ALL, SELF, getEmployeeCollections } = require('./employee_collection.service');
const { getMonthly } = require('./monthly.service');
const { objectId } = require('../borrowers/borrower.validation');
const { assignedToQuery } = require('../loans/loan.dealer');

const kamaiQuery = z
  .object({
    period: z.enum(Object.values(PERIOD), { error: 'Choose month or year' }).default(PERIOD.MONTH),
    year: z.coerce.number().int().min(2000, 'Year is too old').max(2100, 'Year is too far').optional(),
    // Owner, 18 Dec 2026: a from–to range instead of a year (month bars inside it).
    from: day('From').optional(),
    to: day('To').optional(),
    // Owner, 18 Dec 2026: "self" = the lender's own loans, or a dealer name.
    assignedTo: assignedToQuery.optional(),
  })
  .superRefine(checkRange);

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

const statementQuery = statementQueryFor(
  Object.values(TYPE),
  'Choose expected, collection, lent, overdue, interest or penalty',
  // "self" = the lender's own loans, or a dealer name.
  { assignedTo: assignedToQuery.optional() },
);

const employeesQuery = z
  .object({
    from: day('From'),
    to: day('To'),
    who: z.union([z.enum([ALL, SELF]), objectId('employee id')], { error: 'Choose all, self or an employee' }).optional(),
  })
  .superRefine(checkRange);

const router = express.Router();

router.use(asyncHandler(requireAuth), requireOwner);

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

// Who collected how much: every employee, and the lender's own payments.
router.get(
  '/employees',
  validate({ query: employeesQuery }),
  asyncHandler(async (req, res) => {
    const report = await getEmployeeCollections(req.user.id, req.valid.query);
    return ApiResponse.ok(res, { report });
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
