const ApiError = require('../../utils/ApiError');
const ApiResponse = require('../../utils/ApiResponse');
const paymentService = require('./payment.service');
const { idempotencyKey } = require('../loans/loan.validation');

async function preview(req, res) {
  const data = await paymentService.previewPayment(req.user.id, req.valid.params.loanId, req.valid.body);
  return ApiResponse.ok(res, { preview: data });
}

async function collect(req, res) {
  const key = idempotencyKey.safeParse(req.get('Idempotency-Key') ?? undefined);
  if (!key.success) throw ApiError.badRequest(key.error.issues[0].message);
  const { payment, loan, replayed } = await paymentService.collectPayment(
    req.user.id,
    req.valid.params.loanId,
    req.valid.body,
    { idempotencyKey: key.data },
  );
  return replayed
    ? ApiResponse.ok(res, { payment, loan }, 'Payment already saved')
    : ApiResponse.created(res, { payment, loan }, 'Payment saved');
}

async function undo(req, res) {
  const { loanId, paymentId } = req.valid.params;
  const data = await paymentService.undoPayment(req.user.id, loanId, paymentId, req.valid.body);
  return ApiResponse.ok(res, data, 'Payment undone');
}

async function penalty(req, res) {
  const key = idempotencyKey.safeParse(req.get('Idempotency-Key') ?? undefined);
  if (!key.success) throw ApiError.badRequest(key.error.issues[0].message);
  const { loan, replayed } = await paymentService.adjustPenalty(
    req.user.id,
    req.valid.params.loanId,
    req.valid.body,
    { idempotencyKey: key.data },
  );
  const done = req.valid.body.action === 'waive' ? 'Penalty waived' : 'Penalty added';
  return ApiResponse.ok(res, { loan }, replayed ? 'Already saved' : done);
}

async function settlement(req, res) {
  const data = await paymentService.settlementQuote(req.user.id, req.valid.params.loanId, req.valid.query);
  return ApiResponse.ok(res, { settlement: data });
}

async function settle(req, res) {
  const key = idempotencyKey.safeParse(req.get('Idempotency-Key') ?? undefined);
  if (!key.success) throw ApiError.badRequest(key.error.issues[0].message);
  const { payment, loan, replayed } = await paymentService.settleLoan(
    req.user.id,
    req.valid.params.loanId,
    req.valid.body,
    { idempotencyKey: key.data },
  );
  return replayed
    ? ApiResponse.ok(res, { payment, loan }, 'Already settled')
    : ApiResponse.created(res, { payment, loan }, 'Loan settled');
}

async function cancel(req, res) {
  const data = await paymentService.cancelLoan(req.user.id, req.valid.params.loanId, req.valid.body);
  return ApiResponse.ok(res, data, 'Loan cancelled');
}

async function transactions(req, res) {
  const data = await paymentService.listTransactions(req.user.id, req.valid.params.loanId);
  return ApiResponse.ok(res, data);
}

module.exports = { preview, collect, undo, penalty, settlement, settle, cancel, transactions };
