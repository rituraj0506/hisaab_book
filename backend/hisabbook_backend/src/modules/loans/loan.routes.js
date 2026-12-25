const express = require('express');
const { requireAuth, requireOwner } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const controller = require('./loan.controller');
const {
  createLoanSchema,
  previewLoanSchema,
  loanIdParams,
  loanDetailsQuery,
  listLoansQuery,
} = require('./loan.validation');
const { assetPatchSchema } = require('./loan.asset');

const router = express.Router();

router.use(asyncHandler(requireAuth), requireOwner);

// No edit or delete of a loan's money once money has touched it: amounts never change (P8).
// Only what the loan is for and its vehicle / asset numbers can be changed (loan.asset.js).
router.post('/preview', validate({ body: previewLoanSchema }), asyncHandler(controller.preview));
router.get('/next-number', asyncHandler(controller.nextNumber));
router.get('/counts', asyncHandler(controller.counts));
// Dealer names already used ("Assigned to"), for the report / loans filters.
router.get('/dealers', asyncHandler(controller.dealers));
router.post('/', validate({ body: createLoanSchema }), asyncHandler(controller.create));
router.get('/', validate({ query: listLoansQuery }), asyncHandler(controller.list));
router.get(
  '/:loanId',
  validate({ params: loanIdParams, query: loanDetailsQuery }),
  asyncHandler(controller.getOne),
);

// Correct a loan entered with a mistake: only while nothing but the money given is on it
// (loan.correct.js). Money that was touched never changes (P8).
router.put(
  '/:loanId',
  validate({ params: loanIdParams, body: createLoanSchema }),
  asyncHandler(controller.correct),
);

router.patch(
  '/:loanId/asset',
  validate({ params: loanIdParams, body: assetPatchSchema }),
  asyncHandler(controller.updateAsset),
);

module.exports = router;
