const User = require('./user.model');
const { ROLES, USER_STATUS } = require('../../constants/roles');

const userRepository = {
  create(data) {
    return User.create(data);
  },

  findById(id, { withPassword = false } = {}) {
    const query = User.findById(id);
    if (withPassword) query.select('+passwordHash');
    return query.lean();
  },

  /** Active, and for an employee the lender they work for is active too. */
  async canUseApp(user) {
    if (!user || user.status !== USER_STATUS.ACTIVE) return false;
    if (user.role !== ROLES.EMPLOYEE) return true;
    return Boolean(await User.exists({ _id: user.ownerId, status: USER_STATUS.ACTIVE }));
  },

  /** A lender's employees: Map id -> { id, name, active }. */
  async employeeNames(ownerId) {
    const users = await User.find({ ownerId, role: ROLES.EMPLOYEE }).select('name status').lean();
    return new Map(
      users.map((u) => {
        const id = u._id.toString();
        return [id, { id, name: u.name, active: u.status === USER_STATUS.ACTIVE }];
      }),
    );
  },

  /** New password (chosen by the user, so no longer temporary) and the next token version. Returns the user after. */
  setPassword(id, passwordHash) {
    return User.findByIdAndUpdate(
      id,
      { $set: { passwordHash }, $unset: { mustChangePassword: 1 }, $inc: { tokenVersion: 1 } },
      { returnDocument: 'after' },
    ).lean();
  },

  findByMobile(mobile, { withPassword = false } = {}) {
    const query = User.findOne({ mobile });
    if (withPassword) query.select('+passwordHash');
    return query.lean();
  },

  updateProfile(id, changes) {
    return User.findByIdAndUpdate(id, { $set: changes }, { new: true, runValidators: true }).lean();
  },
};

module.exports = userRepository;
