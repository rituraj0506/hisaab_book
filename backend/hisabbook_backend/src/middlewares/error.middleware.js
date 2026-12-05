const mongoose = require('mongoose');
const env = require('../config/env');
const logger = require('../config/logger');
const ApiError = require('../utils/ApiError');

/** Turns any error into { success: false, message, errors? } with the right status. */
// eslint-disable-next-line no-unused-vars
function errorHandler(err, req, res, next) {
  let error = err;

  if (err instanceof mongoose.Error.CastError) {
    error = ApiError.badRequest(`Invalid ${err.path}`);
  } else if (err instanceof mongoose.Error.ValidationError) {
    error = ApiError.badRequest(
      'Please check the highlighted fields',
      Object.values(err.errors).map((e) => ({ field: e.path, message: e.message })),
    );
  } else if (err && err.code === 11000) {
    const field = Object.keys(err.keyPattern || {}).filter((k) => k !== 'ownerId')[0] || 'value';
    error = ApiError.conflict(`This ${field} is already registered`);
  } else if (err && err.type === 'entity.parse.failed') {
    error = ApiError.badRequest('Request body is not valid JSON');
  } else if (err && err.type === 'entity.too.large') {
    error = new ApiError(413, 'Request body is too large');
  } else if (!(err instanceof ApiError)) {
    logger.error({ err, method: req.method, url: req.originalUrl }, 'Unhandled error');
    error = new ApiError(500, 'Something went wrong. Please try again.');
    if (!env.isProduction) error.stack = err.stack;
  }

  const body = { success: false, message: error.message };
  if (error.code) body.code = error.code;
  if (error.errors) body.errors = error.errors;
  if (error.data !== undefined) body.data = error.data;
  if (error.statusCode === 500 && !env.isProduction && !env.isTest) body.stack = err.stack;

  res.status(error.statusCode || 500).json(body);
}

module.exports = errorHandler;
