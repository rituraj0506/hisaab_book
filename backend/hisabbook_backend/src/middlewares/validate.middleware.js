const ApiError = require('../utils/ApiError');

/**
 * validate({ body, query, params }) with zod schemas.
 * Parsed (cleaned, defaulted) values are put on req.valid.body / .query / .params.
 * Unknown body fields are dropped by the schemas, so a forged "ownerId" never gets through.
 */
const validate = (schemas) => (req, res, next) => {
  req.valid = {};
  const errors = [];

  for (const part of ['params', 'query', 'body']) {
    const schema = schemas[part];
    if (!schema) continue;
    const result = schema.safeParse(req[part] ?? {});
    if (result.success) {
      req.valid[part] = result.data;
    } else {
      for (const issue of result.error.issues) {
        errors.push({
          field: [part, ...issue.path].join('.'),
          message: issue.message,
        });
      }
    }
  }

  if (errors.length) {
    return next(ApiError.badRequest('Please check the highlighted fields', errors));
  }
  return next();
};

module.exports = validate;
