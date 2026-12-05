const express = require('express');
const { requireAuth } = require('../../middlewares/auth.middleware');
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

const router = express.Router();

router.use(asyncHandler(requireAuth));

// No edit or delete routes on purpose: a saved loan never changes (decision P8).
router.post('/preview', validate({ body: previewLoanSchema }), asyncHandler(controller.preview));
router.get('/next-number', asyncHandler(controller.nextNumber));
router.get('/counts', asyncHandler(controller.counts));
router.post('/', validate({ body: createLoanSchema }), asyncHandler(controller.create));
router.get('/', validate({ query: listLoansQuery }), asyncHandler(controller.list));
router.get(
  '/:loanId',
  validate({ params: loanIdParams, query: loanDetailsQuery }),
  asyncHandler(controller.getOne),
);

module.exports = router;
