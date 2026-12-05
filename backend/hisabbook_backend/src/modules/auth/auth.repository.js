const User = require('../users/user.model');

// Keep at most this many logged-in devices per user; the oldest is dropped.
const MAX_SESSIONS = 10;

const authRepository = {
  /** Adds a refresh session and removes expired / oldest ones. */
  async addSession(userId, session) {
    await User.updateOne(
      { _id: userId },
      {
        $push: {
          refreshSessions: { $each: [session], $sort: { createdAt: -1 }, $slice: MAX_SESSIONS },
        },
        $set: { lastLoginAt: new Date() },
      },
    );
    await User.updateOne(
      { _id: userId },
      { $pull: { refreshSessions: { expiresAt: { $lte: new Date() } } } },
    );
  },

  /**
   * Removes one session atomically. Returns true only if it existed, so two
   * requests racing with the same refresh token can't both succeed.
   */
  async consumeSession(userId, tokenHash) {
    const result = await User.updateOne(
      { _id: userId, 'refreshSessions.tokenHash': tokenHash },
      { $pull: { refreshSessions: { tokenHash } } },
    );
    return result.modifiedCount === 1;
  },

  /** Logs the user out of every device. */
  revokeAllSessions(userId) {
    return User.updateOne({ _id: userId }, { $set: { refreshSessions: [] } });
  },
};

module.exports = authRepository;
