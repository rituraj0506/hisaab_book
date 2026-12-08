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

// Session refresh: every phone does this about every 15 minutes, and many phones can share
// one IP (mobile networks). A stolen refresh token works only once, so a higher limit is safe.
const refreshLimiter = rateLimit({
  windowMs: 15 * 60 * 1000,
  limit: 300,
  standardHeaders: 'draft-8',
  legacyHeaders: false,
  skip: () => env.isTest,
  message: message('Too many attempts. Please try again in a few minutes.'),
});

module.exports = { apiLimiter, authLimiter, refreshLimiter };
