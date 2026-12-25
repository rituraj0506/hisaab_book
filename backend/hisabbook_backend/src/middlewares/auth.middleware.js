const jwt = require('jsonwebtoken');
const env = require('../config/env');
const ApiError = require('../utils/ApiError');
const userRepository = require('../modules/users/user.repository');
const { ROLES, permissionsOf } = require('../constants/roles');

/**
 * Requires "Authorization: Bearer <access token>".
 * Sets req.user = { id, role, ownerId }: ownerId is the lender an employee works for (a lender: own id). Every owner-scoped query must use req.user.id,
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
  if (!(await userRepository.canUseApp(user))) {
    return next(ApiError.unauthorized('Account not active'));
  }
  if ((payload.tv ?? 0) !== (user.tokenVersion ?? 0)) {
    return next(ApiError.unauthorized('Password was changed. Please log in again.'));
  }

  // Accounts from before employees existed may have no role: they are lenders.
  const role = user.role ?? ROLES.OWNER;
  // Until the temporary password is changed, only /auth/… (me, change password) works.
  if (user.mustChangePassword && role === ROLES.EMPLOYEE && !req.baseUrl.endsWith('/auth')) {
    return next(new ApiError(403, 'Set your own password first', undefined, { code: 'MUST_CHANGE_PASSWORD' }));
  }

  const id = user._id.toString();
  req.user = { id, role, ownerId: role === ROLES.EMPLOYEE ? String(user.ownerId) : id };
  if (role === ROLES.EMPLOYEE) req.user.permissions = permissionsOf(user);
  return next();
}

/**
 * After requireAuth, on every lender route: an employee login is refused. Every new router needs
 * this or its own role check (tests/isolation_sweep.test.js fails otherwise).
 */
function requireOwner(req, res, next) {
  if (req.user?.role === ROLES.OWNER) return next();
  return next(new ApiError(403, 'Only the lender can do this', undefined, { code: 'OWNER_ONLY' }));
}

/** After requireAuth, on the employee's own routes (/staff). */
function requireStaff(req, res, next) {
  if (req.user?.role === ROLES.EMPLOYEE) return next();
  return next(new ApiError(403, 'This is for employees only', undefined, { code: 'STAFF_ONLY' }));
}

/** Refuses an employee whose lender has switched this feature off. */
function assertAllowed(user, permission) {
  if (user.permissions?.[permission]) return;
  throw new ApiError(403, 'This is turned off for you. Ask your lender.', undefined, { code: 'FEATURE_OFF' });
}

module.exports = { requireAuth, requireOwner, requireStaff, assertAllowed };
