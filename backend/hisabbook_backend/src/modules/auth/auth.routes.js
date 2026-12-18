const express = require('express');
const { requireAuth } = require('../../middlewares/auth.middleware');
const { authLimiter, refreshLimiter } = require('../../middlewares/rate_limit.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const controller = require('./auth.controller');
const { registerSchema, loginSchema, refreshSchema, changePasswordSchema } = require('./auth.validation');

const router = express.Router();

router.post('/register', authLimiter, validate({ body: registerSchema }), asyncHandler(controller.register));
router.post('/login', authLimiter, validate({ body: loginSchema }), asyncHandler(controller.login));
router.post('/refresh', refreshLimiter, validate({ body: refreshSchema }), asyncHandler(controller.refresh));
router.post('/logout', validate({ body: refreshSchema }), asyncHandler(controller.logout));
router.get('/me', asyncHandler(requireAuth), asyncHandler(controller.me));
// Logged in: current + new password. Every other device is logged out; this one gets new tokens.
router.post(
  '/change-password',
  authLimiter,
  asyncHandler(requireAuth),
  validate({ body: changePasswordSchema }),
  asyncHandler(controller.changePassword),
);

module.exports = router;
