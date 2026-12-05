const express = require('express');
const { z } = require('zod');
const { requireAuth } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const ApiResponse = require('../../utils/ApiResponse');
const { VIEW, listCollections } = require('./collection.service');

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

const router = express.Router();

router.use(asyncHandler(requireAuth));

router.get(
  '/',
  validate({ query: collectionsQuery }),
  asyncHandler(async (req, res) => {
    const data = await listCollections(req.user.id, req.valid.query);
    return ApiResponse.ok(res, data);
  }),
);

module.exports = router;
module.exports.collectionsQuery = collectionsQuery;
