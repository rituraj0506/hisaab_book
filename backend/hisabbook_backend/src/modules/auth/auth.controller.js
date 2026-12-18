const ApiResponse = require('../../utils/ApiResponse');
const userService = require('../users/user.service');
const authService = require('./auth.service');

async function register(req, res) {
  const data = await authService.register(req.valid.body);
  return ApiResponse.created(res, data, 'Account created');
}

async function login(req, res) {
  const data = await authService.login(req.valid.body);
  return ApiResponse.ok(res, data, 'Logged in');
}

async function refresh(req, res) {
  const data = await authService.refresh(req.valid.body);
  return ApiResponse.ok(res, data, 'Session refreshed');
}

async function logout(req, res) {
  await authService.logout(req.valid.body);
  return ApiResponse.ok(res, null, 'Logged out');
}

async function me(req, res) {
  const user = await userService.getProfile(req.user.id);
  return ApiResponse.ok(res, { user });
}

async function changePassword(req, res) {
  const data = await authService.changePassword(req.user.id, req.valid.body);
  return ApiResponse.ok(res, data, 'Password changed');
}

module.exports = { register, login, refresh, logout, me, changePassword };
