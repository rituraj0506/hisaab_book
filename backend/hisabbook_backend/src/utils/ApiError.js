/**
 * An error that becomes an HTTP response with this status and message.
 * `code` (machine-readable, e.g. BORROWER_DELETED) and `data` (extra details)
 * are optional and are sent to the app so it can react, not just show text.
 */
class ApiError extends Error {
  constructor(statusCode, message, errors = undefined, { code, data } = {}) {
    super(message);
    this.name = 'ApiError';
    this.statusCode = statusCode;
    this.errors = errors;
    this.code = code;
    this.data = data;
  }

  static badRequest(message = 'Bad request', errors) {
    return new ApiError(400, message, errors);
  }

  static unauthorized(message = 'Unauthorized') {
    return new ApiError(401, message);
  }

  static forbidden(message = 'Forbidden') {
    return new ApiError(403, message);
  }

  static notFound(message = 'Not found') {
    return new ApiError(404, message);
  }

  static conflict(message = 'Already exists', extra = {}) {
    return new ApiError(409, message, undefined, extra);
  }
}

module.exports = ApiError;
