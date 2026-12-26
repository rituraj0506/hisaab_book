const express = require('express');
const { z } = require('zod');
const { requireAuth, requireOwner } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const ApiResponse = require('../../utils/ApiResponse');
const { objectId } = require('../borrowers/borrower.validation');
const { REQUEST_STATUS } = require('./collection_request.model');
const { listForLender, approveRequest, rejectRequest } = require('./collection_request.service');

const listQuery = z.object({
  status: z.enum(Object.values(REQUEST_STATUS), { error: 'Choose pending, approved, rejected, cancelled or undone' })
    .default(REQUEST_STATUS.PENDING),
  employeeId: objectId('employee id').optional(),
  loanId: objectId('loan id').optional(),
  cursor: objectId('collection id').optional(),
});
const requestParams = z.object({ requestId: objectId('collection id') });
const rejectSchema = z.object({
  reason: z
    .string({ error: 'Say why this collection is rejected' })
    .trim()
    .min(3, 'Say why this collection is rejected')
    .max(200, 'Reason is too long'),
});

const router = express.Router();

// The lender decides; employees have /staff/collections.
router.use(asyncHandler(requireAuth), requireOwner);

router.get(
  '/',
  validate({ query: listQuery }),
  asyncHandler(async (req, res) => ApiResponse.ok(res, await listForLender(req.user.id, req.valid.query))),
);
router.post(
  '/:requestId/approve',
  validate({ params: requestParams }),
  asyncHandler(async (req, res) =>
    ApiResponse.ok(res, await approveRequest(req.user.id, req.valid.params.requestId), 'Collection approved')),
);
router.post(
  '/:requestId/reject',
  validate({ params: requestParams, body: rejectSchema }),
  asyncHandler(async (req, res) =>
    ApiResponse.ok(res, await rejectRequest(req.user.id, req.valid.params.requestId, req.valid.body), 'Collection rejected')),
);

module.exports = router;
