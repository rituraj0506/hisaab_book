const User = require('./user.model');

const userRepository = {
  create(data) {
    return User.create(data);
  },

  findById(id, { withPassword = false } = {}) {
    const query = User.findById(id);
    if (withPassword) query.select('+passwordHash');
    return query.lean();
  },

  /** New password and the next token version. Returns the user after. */
  setPassword(id, passwordHash) {
    return User.findByIdAndUpdate(
      id,
      { $set: { passwordHash }, $inc: { tokenVersion: 1 } },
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
