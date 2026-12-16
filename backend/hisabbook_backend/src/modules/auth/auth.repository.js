const mongoose = require('mongoose');
const User = require('../users/user.model');

// Keep at most this many logged-in devices per user; the oldest is dropped.
const MAX_SESSIONS = 10;

// A refresh token that was just swapped still works for this long. The phone may never have
// received the new pair (slow server waking up, weak network, app sent to the background) and
// then sends the old token again; that must not look like theft (owner, 16 Dec 2026).
const REUSE_WINDOW_MS = 2 * 60 * 1000;

const authRepository = {
  REUSE_WINDOW_MS,

  /** Adds a refresh session and removes expired / oldest / long-rotated ones. */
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
    const now = Date.now();
    await User.updateOne(
      { _id: userId },
      {
        $pull: {
          refreshSessions: {
            $or: [
              { expiresAt: { $lte: new Date(now) } },
              { rotatedAt: { $lte: new Date(now - REUSE_WINDOW_MS) } },
            ],
          },
        },
      },
    );
  },

  /**
   * Uses a refresh session for a refresh. Returns
   *  - 'fresh'  : first use; it is now marked rotated (atomic, so only one racer gets this),
   *  - 'grace'  : used again within REUSE_WINDOW_MS of its first use (lost answer, parallel call),
   *  - 'reused' : unknown, or used again after the window: treat as stolen.
   */
  async rotateSession(userId, tokenHash) {
    const now = new Date();
    const first = await User.updateOne(
      {
        _id: userId,
        refreshSessions: { $elemMatch: { tokenHash, rotatedAt: { $exists: false } } },
      },
      { $set: { 'refreshSessions.$.rotatedAt': now } },
    );
    if (first.modifiedCount === 1) return 'fresh';

    // Native driver (refreshSessions is hidden by the schema): cast the id by hand.
    const doc = await User.collection.findOne(
      { _id: new mongoose.Types.ObjectId(String(userId)), 'refreshSessions.tokenHash': tokenHash },
      { projection: { 'refreshSessions.$': 1 } },
    );
    const session = doc?.refreshSessions?.[0];
    if (session?.rotatedAt && now - session.rotatedAt <= REUSE_WINDOW_MS) return 'grace';
    return 'reused';
  },

  /** Removes one session (logout). Returns true only if it existed. */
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
