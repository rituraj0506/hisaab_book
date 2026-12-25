const mongoose = require('mongoose');
const { ROLES, USER_STATUS, DEFAULT_PERMISSIONS } = require('../../constants/roles');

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
    // Employees only: the lender they work for, and their details (employees module).
    ownerId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'User',
      required: function isEmployee() {
        return this.role === ROLES.EMPLOYEE;
      },
    },
    designation: { type: String, trim: true, maxlength: 60 },
    address: { type: String, trim: true, maxlength: 300 },
    joinedOn: { type: Date },
    // Features switched on or off by the lender (only the ones that were set; see permissionsOf).
    permissions: {
      type: new mongoose.Schema(
        Object.fromEntries(Object.keys(DEFAULT_PERMISSIONS).map((k) => [k, { type: Boolean }])),
        { _id: false },
      ),
      default: undefined,
    },
    // Logged in with a temporary password from the lender: must set their own first.
    mustChangePassword: { type: Boolean, default: undefined },
    status: { type: String, enum: Object.values(USER_STATUS), default: USER_STATUS.ACTIVE },
    refreshSessions: { type: [refreshSessionSchema], default: [], select: false },
    lastLoginAt: { type: Date },
  },
  { timestamps: true },
);

userSchema.index({ mobile: 1 }, { unique: true });
// A lender's employees.
userSchema.index({ ownerId: 1 }, { partialFilterExpression: { ownerId: { $type: 'objectId' } } });

module.exports = mongoose.models.User || mongoose.model('User', userSchema);
