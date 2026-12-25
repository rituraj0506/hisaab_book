const ApiError = require('../../utils/ApiError');
const userRepository = require('./user.repository');
const { ROLES, permissionsOf } = require('../../constants/roles');

/** The only shape of a user the API ever returns (no password hash, no sessions). */
function toPublicUser(user) {
  return {
    id: user._id.toString(),
    name: user.name,
    mobile: user.mobile,
    businessName: user.businessName ?? null,
    role: user.role,
    createdAt: user.createdAt,
    ...(user.role === ROLES.EMPLOYEE
      ? {
          designation: user.designation ?? null,
          mustChangePassword: Boolean(user.mustChangePassword),
          permissions: permissionsOf(user),
        }
      : {}),
  };
}

async function getProfile(userId) {
  const user = await userRepository.findById(userId);
  if (!user) throw ApiError.notFound('User not found');
  return toPublicUser(user);
}

async function updateProfile(userId, changes) {
  const user = await userRepository.updateProfile(userId, changes);
  if (!user) throw ApiError.notFound('User not found');
  return toPublicUser(user);
}

module.exports = { toPublicUser, getProfile, updateProfile };
