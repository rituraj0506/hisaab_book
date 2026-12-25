const express = require('express');
const { z } = require('zod');
const { requireAuth, requireOwner } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const ApiResponse = require('../../utils/ApiResponse');
const { VIEW, listCollections } = require('./collection.service');
const { MODE, listDues } = require('./dues.service');
const { isValidDate, daysBetween } = require('../loans/engine');

const collectionsQuery = z.object({
  view: z.enum(Object.values(VIEW), { error: 'Choose today, overdue or upcoming' }).default(VIEW.TODAY),
  // "Coming up" window: tomorrow up to this many days ahead.
  days: z.coerce.number().int().min(1, 'At least 1 day').max(31, 'At most 31 days').default(7),
  // Borrower name, mobile or loan number
  search: z.string().trim().max(100).optional(),
  // Paging: items per page, and the nextCursor of the page before.
  limit: z.coerce.number().int().min(1).max(100).default(30),
  cursor: z.string().max(500).optional(),
});

const MAX_RANGE_DAYS = 366;
const day = (label) => z.string().refine(isValidDate, `${label}: use a real date, YYYY-MM-DD`);

// By date (client requirement #2): collect = still to collect on the chosen dates (default today);
// overdue = due on the chosen dates and still unpaid today (default: every late kisht).
const duesQuery = z
  .object({
    mode: z.enum(Object.values(MODE), { error: 'Choose collect or overdue' }).default(MODE.COLLECT),
    from: day('From').optional(),
    to: day('To').optional(),
    search: z.string().trim().max(100).optional(),
    limit: z.coerce.number().int().min(1).max(100).default(30),
    cursor: z.string().max(500).optional(),
  })
  .superRefine((q, ctx) => {
    if (q.from && q.to) {
      if (q.from > q.to) ctx.addIssue({ code: 'custom', path: ['to'], message: 'To must be on or after From' });
      else if (daysBetween(q.from, q.to) > MAX_RANGE_DAYS) {
        ctx.addIssue({ code: 'custom', path: ['to'], message: 'Choose at most one year' });
      }
    }
  });

const router = express.Router();

router.use(asyncHandler(requireAuth), requireOwner);

router.get(
  '/',
  validate({ query: collectionsQuery }),
  asyncHandler(async (req, res) => {
    const data = await listCollections(req.user.id, req.valid.query);
    return ApiResponse.ok(res, data);
  }),
);

router.get(
  '/dues',
  validate({ query: duesQuery }),
  asyncHandler(async (req, res) => {
    const data = await listDues(req.user.id, req.valid.query);
    return ApiResponse.ok(res, data);
  }),
);

module.exports = router;
module.exports.collectionsQuery = collectionsQuery;
