const ApiResponse = require('../../utils/ApiResponse');
const borrowerService = require('./borrower.service');
const loanService = require('../loans/loan.service');

async function create(req, res) {
  const borrower = await borrowerService.createBorrower(req.user.id, req.valid.body);
  return ApiResponse.created(res, { borrower }, 'Borrower added');
}

async function list(req, res) {
  const data = await borrowerService.listBorrowers(req.user.id, req.valid.query);
  return ApiResponse.ok(res, data);
}

async function getOne(req, res) {
  const borrower = await borrowerService.getBorrower(req.user.id, req.valid.params.borrowerId);
  return ApiResponse.ok(res, { borrower });
}

async function update(req, res) {
  const borrower = await borrowerService.updateBorrower(
    req.user.id,
    req.valid.params.borrowerId,
    req.valid.body,
  );
  return ApiResponse.ok(res, { borrower }, 'Borrower updated');
}

async function remove(req, res) {
  const data = await borrowerService.deleteBorrower(req.user.id, req.valid.params.borrowerId);
  const message = data.result === 'deleted' ? 'Borrower deleted' : 'Borrower deleted. Loan history is kept.';
  return ApiResponse.ok(res, data, message);
}

async function restore(req, res) {
  const borrower = await borrowerService.restoreBorrower(
    req.user.id,
    req.valid.params.borrowerId,
    req.valid.body,
  );
  return ApiResponse.ok(res, { borrower }, 'Borrower restored');
}

async function listLoans(req, res) {
  const { borrowerId } = req.valid.params;
  await borrowerService.assertOwned(req.user.id, borrowerId);
  const data = await loanService.listLoans(req.user.id, { ...req.valid.query, borrowerId });
  return ApiResponse.ok(res, data);
}

module.exports = { create, list, getOne, update, remove, restore, listLoans };
