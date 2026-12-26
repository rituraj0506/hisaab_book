const express = require('express');
const { z } = require('zod');
const { requireAuth, requireStaff, assertAllowed } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const ApiResponse = require('../../utils/ApiResponse');
const { borrowerIdParams, staffBorrowerSchema } = require('../borrowers/borrower.validation');
const ApiError = require('../../utils/ApiError');
const { objectId } = require('../borrowers/borrower.validation');
const { collectPaymentSchema, loanIdParams } = require('../payments/payment.validation');
const { idempotencyKey } = require('../loans/loan.validation');
const { REQUEST_STATUS } = require('../collection_requests/collection_request.model');
const { createRequest, listOwn, cancelOwn } = require('../collection_requests/collection_request.service');
const { VIEW, getHome, listBorrowers, getBorrower, addBorrower } = require('./staff.service');
const { statementQueryFor } = require('../reports/report.validation');
const { STAFF_REPORTS, getStaffReport } = require('./staff_report.service');

const borrowersQuery = z.object({
  view: z.enum(Object.values(VIEW), { error: 'Choose all, today or overdue' }).default(VIEW.ALL),
});

const collectionsQuery = z.object({
  status: z.enum(Object.values(REQUEST_STATUS), { error: 'Choose pending, approved, rejected, cancelled or undone' }).optional(),
  before: objectId('collection id').optional(),
});
const reportQuery = statementQueryFor(STAFF_REPORTS, 'Choose expected, overdue or penalty');
const requestParams = z.object({ requestId: objectId('collection id') });

// The feature an employee needs for a list (their own borrowers: always).
const NEEDS = { [VIEW.TODAY]: 'collectPayment', [VIEW.OVERDUE]: 'overdue' };

const router = express.Router();

// Only employees; a lender has their own screens.
router.use(asyncHandler(requireAuth), requireStaff);

router.get('/home', asyncHandler(async (req, res) => ApiResponse.ok(res, { home: await getHome(req.user) })));
router.get(
  '/borrowers',
  validate({ query: borrowersQuery }),
  asyncHandler(async (req, res) => {
    const { view } = req.valid.query;
    if (NEEDS[view]) assertAllowed(req.user, NEEDS[view]);
    return ApiResponse.ok(res, await listBorrowers(req.user, { view }));
  }),
);
// A new borrower, never a loan (Feature 8).
router.post(
  '/borrowers',
  validate({ body: staffBorrowerSchema }),
  asyncHandler(async (req, res) => {
    assertAllowed(req.user, 'addBorrower');
    return ApiResponse.created(res, { borrower: await addBorrower(req.user, req.valid.body) }, 'Borrower added');
  }),
);
router.get(
  '/borrowers/:borrowerId',
  validate({ params: borrowerIdParams }),
  asyncHandler(async (req, res) =>
    ApiResponse.ok(res, { borrower: await getBorrower(req.user, req.valid.params.borrowerId) })),
);

// Money collected: waits for the lender, the loan does not change (Feature 4).
router.post(
  '/loans/:loanId/collections',
  validate({ params: loanIdParams, body: collectPaymentSchema }),
  asyncHandler(async (req, res) => {
    assertAllowed(req.user, 'collectPayment');
    const key = idempotencyKey.safeParse(req.get('Idempotency-Key') ?? undefined);
    if (!key.success) throw ApiError.badRequest(key.error.issues[0].message);
    const { collection, replayed } = await createRequest(
      req.user,
      req.valid.params.loanId,
      req.valid.body,
      { idempotencyKey: key.data },
    );
    return replayed
      ? ApiResponse.ok(res, { collection }, 'Collection already saved')
      : ApiResponse.created(res, { collection }, 'Collection sent for approval');
  }),
);
// Own collections: also after Collect payment is switched off.
router.get(
  '/collections',
  validate({ query: collectionsQuery }),
  asyncHandler(async (req, res) => ApiResponse.ok(res, await listOwn(req.user, req.valid.query))),
);
router.post(
  '/collections/:requestId/cancel',
  validate({ params: requestParams }),
  asyncHandler(async (req, res) =>
    ApiResponse.ok(res, await cancelOwn(req.user, req.valid.params.requestId), 'Collection cancelled')),
);

// Expected repayments, overdue and penalty of their own borrowers (Feature 9).
router.get(
  '/reports',
  validate({ query: reportQuery }),
  asyncHandler(async (req, res) => {
    assertAllowed(req.user, 'downloadReports');
    return ApiResponse.ok(res, { statement: await getStaffReport(req.user, req.valid.query) });
  }),
);

module.exports = router;
