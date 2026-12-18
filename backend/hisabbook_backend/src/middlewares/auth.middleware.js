const jwt = require('jsonwebtoken');
const env = require('../config/env');
const ApiError = require('../utils/ApiError');
const userRepository = require('../modules/users/user.repository');
const { USER_STATUS } = require('../constants/roles');

/**
 * Requires "Authorization: Bearer <access token>".
 * Sets req.user = { id, role }. Every owner-scoped query must use req.user.id,
 * never an ownerId sent by the app.
 */
async function requireAuth(req, res, next) {
  const header = req.headers.authorization || '';
  const [scheme, token] = header.split(' ');
  if (scheme !== 'Bearer' || !token) {
    return next(ApiError.unauthorized('Login required'));
  }

  let payload;
  try {
    payload = jwt.verify(token, env.JWT_ACCESS_SECRET, { algorithms: ['HS256'] });
  } catch (err) {
    const message = err.name === 'TokenExpiredError' ? 'Session expired' : 'Invalid token';
    return next(ApiError.unauthorized(message));
  }
  if (payload.type !== 'access' || !payload.sub) {
    return next(ApiError.unauthorized('Invalid token'));
  }

  const user = await userRepository.findById(payload.sub);
  if (!user || user.status !== USER_STATUS.ACTIVE) {
    return next(ApiError.unauthorized('Account not active'));
  }
  if ((payload.tv ?? 0) !== (user.tokenVersion ?? 0)) {
    return next(ApiError.unauthorized('Password was changed. Please log in again.'));
  }

  req.user = { id: user._id.toString(), role: user.role };
  return next();
}

module.exports = { requireAuth };
