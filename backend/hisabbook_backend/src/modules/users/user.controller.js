const ApiResponse = require('../../utils/ApiResponse');
const userService = require('./user.service');

async function getMe(req, res) {
  const user = await userService.getProfile(req.user.id);
  return ApiResponse.ok(res, { user });
}

async function updateMe(req, res) {
  const user = await userService.updateProfile(req.user.id, req.valid.body);
  return ApiResponse.ok(res, { user }, 'Profile updated');
}

module.exports = { getMe, updateMe };
