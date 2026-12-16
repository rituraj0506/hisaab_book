const bcrypt = require('bcrypt');
const jwt = require('jsonwebtoken');
const env = require('../../config/env');
const ApiError = require('../../utils/ApiError');
const { generateTokenId, sha256 } = require('../../utils/generate_id');
const { USER_STATUS } = require('../../constants/roles');
const userRepository = require('../users/user.repository');
const { toPublicUser } = require('../users/user.service');
const authRepository = require('./auth.repository');

// Lower cost only in tests, so the suite stays fast.
const BCRYPT_ROUNDS = env.isTest ? 4 : 12;

// Compared against when the mobile is unknown, so a wrong mobile and a wrong
// password take the same time and give the same answer.
const DUMMY_HASH = bcrypt.hashSync('dummy-password-for-timing', BCRYPT_ROUNDS);

const INVALID_LOGIN = 'Mobile number or password is wrong';

async function issueTokens(user) {
  const userId = user._id.toString();

  const accessToken = jwt.sign({ sub: userId, role: user.role, type: 'access' }, env.JWT_ACCESS_SECRET, {
    algorithm: 'HS256',
    expiresIn: env.JWT_ACCESS_EXPIRES_IN,
  });

  const jti = generateTokenId();
  const refreshToken = jwt.sign({ sub: userId, type: 'refresh' }, env.JWT_REFRESH_SECRET, {
    algorithm: 'HS256',
    expiresIn: env.JWT_REFRESH_EXPIRES_IN,
    jwtid: jti,
  });
  const { exp } = jwt.decode(refreshToken);
  await authRepository.addSession(userId, {
    tokenHash: sha256(jti),
    expiresAt: new Date(exp * 1000),
    createdAt: new Date(),
  });

  const { exp: accessExp } = jwt.decode(accessToken);
  return { accessToken, refreshToken, accessTokenExpiresAt: new Date(accessExp * 1000).toISOString() };
}

async function register({ name, mobile, password, businessName }) {
  const existing = await userRepository.findByMobile(mobile);
  if (existing) throw ApiError.conflict('This mobile number is already registered');

  const passwordHash = await bcrypt.hash(password, BCRYPT_ROUNDS);
  const user = await userRepository.create({ name, mobile, businessName, passwordHash });
  const tokens = await issueTokens(user);
  return { user: toPublicUser(user), ...tokens };
}

async function login({ mobile, password }) {
  const user = await userRepository.findByMobile(mobile, { withPassword: true });
  const passwordOk = await bcrypt.compare(password, user ? user.passwordHash : DUMMY_HASH);

  if (!user || !passwordOk) throw ApiError.unauthorized(INVALID_LOGIN);
  if (user.status !== USER_STATUS.ACTIVE) throw ApiError.forbidden('This account is disabled');

  const tokens = await issueTokens(user);
  return { user: toPublicUser(user), ...tokens };
}

function verifyRefreshToken(refreshToken) {
  try {
    const payload = jwt.verify(refreshToken, env.JWT_REFRESH_SECRET, { algorithms: ['HS256'] });
    if (payload.type !== 'refresh' || !payload.sub || !payload.jti) throw new Error('wrong type');
    return payload;
  } catch {
    throw ApiError.unauthorized('Session expired. Please log in again.');
  }
}

/** Swaps a refresh token for a new pair. Each refresh token works once. */
async function refresh({ refreshToken }) {
  const payload = verifyRefreshToken(refreshToken);

  const use = await authRepository.rotateSession(payload.sub, sha256(payload.jti));
  if (use === 'reused') {
    // A valid token used again long after it was swapped: it may have been stolen.
    // Log out everywhere. (A second use within a short window is allowed: see rotateSession.)
    await authRepository.revokeAllSessions(payload.sub);
    throw ApiError.unauthorized('Session expired. Please log in again.');
  }

  const user = await userRepository.findById(payload.sub);
  if (!user || user.status !== USER_STATUS.ACTIVE) throw ApiError.unauthorized('Account not active');

  const tokens = await issueTokens(user);
  return { user: toPublicUser(user), ...tokens };
}

/** Ends this device's session. Always succeeds, so logging out twice is harmless. */
async function logout({ refreshToken }) {
  let payload;
  try {
    payload = jwt.verify(refreshToken, env.JWT_REFRESH_SECRET, {
      algorithms: ['HS256'],
      ignoreExpiration: true,
    });
  } catch {
    return;
  }
  if (payload.sub && payload.jti) {
    await authRepository.consumeSession(payload.sub, sha256(payload.jti));
  }
}

module.exports = { register, login, refresh, logout };
