const express = require('express');
const { requireAuth, requireOwner } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const controller = require('./payment.controller');
const statementController = require('../statements/statement.controller');
const {
  previewPaymentSchema,
  collectPaymentSchema,
  undoPaymentSchema,
  penaltySchema,
  settleSchema,
  settlementQuery,
  cancelSchema,
  loanIdParams,
  paymentParams,
} = require('./payment.validation');

// Mounted at /loans/:loanId (mergeParams so :loanId is visible here).
const router = express.Router({ mergeParams: true });

router.use(asyncHandler(requireAuth), requireOwner);

router.post(
  '/payments/preview',
  validate({ params: loanIdParams, body: previewPaymentSchema }),
  asyncHandler(controller.preview),
);
router.post(
  '/payments',
  validate({ params: loanIdParams, body: collectPaymentSchema }),
  asyncHandler(controller.collect),
);
router.post(
  '/payments/:paymentId/undo',
  validate({ params: paymentParams, body: undoPaymentSchema }),
  asyncHandler(controller.undo),
);
router.post(
  '/penalties',
  validate({ params: loanIdParams, body: penaltySchema }),
  asyncHandler(controller.penalty),
);
router.get(
  '/settlement',
  validate({ params: loanIdParams, query: settlementQuery }),
  asyncHandler(controller.settlement),
);
router.post(
  '/settle',
  validate({ params: loanIdParams, body: settleSchema }),
  asyncHandler(controller.settle),
);
router.post(
  '/cancel',
  validate({ params: loanIdParams, body: cancelSchema }),
  asyncHandler(controller.cancel),
);
router.get(
  '/transactions',
  validate({ params: loanIdParams }),
  asyncHandler(controller.transactions),
);

// Statement to share with the borrower (client requirement R4).
router.get('/statement', validate({ params: loanIdParams }), asyncHandler(statementController.forLoan));

module.exports = router;
