const ApiResponse = require('../../utils/ApiResponse');
const { getDashboard } = require('./dashboard.service');

async function summary(req, res) {
  const dashboard = await getDashboard(req.user.id);
  return ApiResponse.ok(res, { dashboard });
}

module.exports = { summary };
