const express = require('express');
const { requireAuth, requireOwner } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const controller = require('./borrower.controller');
const {
  createBorrowerSchema,
  updateBorrowerSchema,
  restoreBorrowerSchema,
  borrowerIdParams,
  listBorrowersQuery,
} = require('./borrower.validation');
const { z } = require('zod');
const { listLoansQuery } = require('../loans/loan.validation');
const statementController = require('../statements/statement.controller');

const statementQuery = z.object({
  scope: z.enum(['all', 'open'], { error: 'Choose all or open' }).default('all'),
});

const router = express.Router();

router.use(asyncHandler(requireAuth), requireOwner);

router.post('/', validate({ body: createBorrowerSchema }), asyncHandler(controller.create));
router.get('/', validate({ query: listBorrowersQuery }), asyncHandler(controller.list));
router.get('/:borrowerId', validate({ params: borrowerIdParams }), asyncHandler(controller.getOne));
// Statement of every loan of the borrower (client requirement R4); a deleted borrower too.
router.get(
  '/:borrowerId/statement',
  validate({ params: borrowerIdParams, query: statementQuery }),
  asyncHandler(statementController.forBorrower),
);
router.patch(
  '/:borrowerId',
  validate({ params: borrowerIdParams, body: updateBorrowerSchema }),
  asyncHandler(controller.update),
);
router.delete('/:borrowerId', validate({ params: borrowerIdParams }), asyncHandler(controller.remove));
router.post(
  '/:borrowerId/restore',
  validate({ params: borrowerIdParams, body: restoreBorrowerSchema }),
  asyncHandler(controller.restore),
);
router.get(
  '/:borrowerId/loans',
  validate({ params: borrowerIdParams, query: listLoansQuery.omit({ borrowerId: true }) }),
  asyncHandler(controller.listLoans),
);

module.exports = router;
