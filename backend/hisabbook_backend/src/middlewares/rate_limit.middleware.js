const { rateLimit } = require('express-rate-limit');
const env = require('../config/env');

const message = (text) => ({ success: false, message: text });

// General limit for every API call.
const apiLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 600,
  standardHeaders: 'draft-8',
  legacyHeaders: false,
  skip: () => env.isTest,
  message: message('Too many requests. Please try again in a few minutes.'),
});

// Stricter limit for login / register / refresh, against password guessing.
const authLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 20,
  standardHeaders: 'draft-8',
  legacyHeaders: false,
  skip: () => env.isTest,
  message: message('Too many attempts. Please try again in 15 minutes.'),
});

module.exports = { apiLimiter, authLimiter };
