const ApiResponse = require('../../utils/ApiResponse');
const { loanStatement, borrowerStatement } = require('./statement.service');

async function forLoan(req, res) {
  const statement = await loanStatement(req.user.id, req.valid.params.loanId);
  return ApiResponse.ok(res, { statement });
}

async function forBorrower(req, res) {
  const statement = await borrowerStatement(req.user.id, req.valid.params.borrowerId, req.valid.query);
  return ApiResponse.ok(res, { statement });
}

module.exports = { forLoan, forBorrower };
