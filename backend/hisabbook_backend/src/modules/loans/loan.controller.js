const ApiError = require('../../utils/ApiError');
const ApiResponse = require('../../utils/ApiResponse');
const { correctLoan } = require('./loan.correct');
const loanService = require('./loan.service');
const { idempotencyKey } = require('./loan.validation');

async function preview(req, res) {
  const { loan, warnings } = await loanService.previewLoan(req.user.id, req.valid.body);
  return ApiResponse.ok(res, { loan, warnings });
}

async function nextNumber(req, res) {
  const loanNumber = await loanService.nextLoanNumber(req.user.id);
  return ApiResponse.ok(res, { loanNumber });
}

async function create(req, res) {
  const key = idempotencyKey.safeParse(req.get('Idempotency-Key') ?? undefined);
  if (!key.success) throw ApiError.badRequest(key.error.issues[0].message);

  const { loan, replayed, warnings = [] } = await loanService.createLoan(req.user.id, req.valid.body, {
    idempotencyKey: key.data,
  });
  // A repeated request gets the first loan back with 200, so the app can tell.
  return replayed
    ? ApiResponse.ok(res, { loan, warnings }, 'Loan already created')
    : ApiResponse.created(res, { loan, warnings }, 'Loan created');
}

async function list(req, res) {
  const data = await loanService.listLoans(req.user.id, req.valid.query);
  return ApiResponse.ok(res, data);
}

async function counts(req, res) {
  const [data, numberPending] = await Promise.all([
    loanService.countLoans(req.user.id),
    loanService.countNumberPending(req.user.id),
  ]);
  return ApiResponse.ok(res, { counts: data, numberPending });
}

/** PATCH /loans/:loanId/asset — purpose / vehicle / chassis / details only (never money). */
async function updateAsset(req, res) {
  const { loan, warnings, changed } = await loanService.updateAsset(
    req.user.id,
    req.valid.params.loanId,
    req.valid.body,
  );
  return ApiResponse.ok(res, { loan, warnings }, changed ? 'Loan details updated' : 'Nothing changed');
}

async function getOne(req, res) {
  const loan = await loanService.getLoan(req.user.id, req.valid.params.loanId, req.valid.query);
  return ApiResponse.ok(res, { loan });
}

async function dealers(req, res) {
  const list = await loanService.listDealers(req.user.id);
  return ApiResponse.ok(res, { dealers: list });
}

async function correct(req, res) {
  const { loan, warnings } = await correctLoan(req.user.id, req.valid.params.loanId, req.valid.body);
  return ApiResponse.ok(res, { loan, warnings }, 'Loan corrected');
}

module.exports = { preview, nextNumber, create, list, counts, getOne, updateAsset, dealers, correct };
