const mongoose = require('mongoose');
const { ROLES, USER_STATUS } = require('../../constants/roles');

// One active login (refresh token) per device. Only a hash of the token id is stored.
const refreshSessionSchema = new mongoose.Schema(
  {
    tokenHash: { type: String, required: true },
    expiresAt: { type: Date, required: true },
    createdAt: { type: Date, default: Date.now },
    // Set when the token is swapped for a new pair; it still works for a short window.
    rotatedAt: { type: Date },
  },
  { _id: false },
);

const userSchema = new mongoose.Schema(
  {
    name: { type: String, required: true, trim: true, maxlength: 100 },
    mobile: { type: String, required: true, trim: true }, // 10 digits, no +91
    businessName: { type: String, trim: true, maxlength: 120 },
    passwordHash: { type: String, required: true, select: false },
    // Goes up by one on every password change; access tokens carry it and an older one is
    // refused, so other phones are logged out at once. Missing = 0 (older accounts).
    tokenVersion: { type: Number, default: 0 },
    role: { type: String, enum: Object.values(ROLES), default: ROLES.OWNER },
    status: { type: String, enum: Object.values(USER_STATUS), default: USER_STATUS.ACTIVE },
    refreshSessions: { type: [refreshSessionSchema], default: [], select: false },
    lastLoginAt: { type: Date },
  },
  { timestamps: true },
);

userSchema.index({ mobile: 1 }, { unique: true });

module.exports = mongoose.models.User || mongoose.model('User', userSchema);
