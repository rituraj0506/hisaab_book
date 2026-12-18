/**
 * Admin password reset (owner, 18 Dec 2026): run on the developer's laptop only, never an API.
 * Gives the account a random temporary password, logs out every phone (sessions cleared, token
 * version up), and writes one line to reset.log (never the password).
 * The user logs in with it and sets a new one in Account → Change password.
 */
const crypto = require('crypto');
const fs = require('fs');
const path = require('path');
const bcrypt = require('bcrypt');
const { mobile: mobileSchema } = require('../src/modules/auth/auth.validation');

const LOG_FILE = path.resolve(__dirname, '../reset.log');

/** "Akf-4821-qzmw": easy to read out on the phone, random enough (10^4 × 26^4 ≈ 4.5 billion). */
function temporaryPassword() {
  const digits = String(crypto.randomInt(0, 10000)).padStart(4, '0');
  const letters = Array.from({ length: 4 }, () => String.fromCharCode(97 + crypto.randomInt(0, 26))).join('');
  return `Akf-${digits}-${letters}`;
}

/** "+91 98765-43210" → "9876543210"; throws on a wrong number. */
function cleanMobile(text) {
  const r = mobileSchema.safeParse(String(text ?? ''));
  if (!r.success) throw new Error('Enter a valid 10-digit mobile number');
  return r.data;
}

/** The account to reset (for the YES question). */
async function findAccount(User, mobileText) {
  const mobile = cleanMobile(mobileText);
  const user = await User.findOne({ mobile }).lean();
  if (!user) throw new Error(`No account with mobile ${mobile}`);
  return user;
}

/**
 * Resets the password of the account with `mobileText`. Returns { user, password } — the
 * temporary password is shown once and stored only as a bcrypt hash.
 */
async function resetPassword(User, mobileText, { rounds = 12, logFile = LOG_FILE, now = new Date() } = {}) {
  const user = await findAccount(User, mobileText);
  const password = temporaryPassword();
  const passwordHash = await bcrypt.hash(password, rounds);
  await User.updateOne(
    { _id: user._id },
    { $set: { passwordHash, refreshSessions: [] }, $inc: { tokenVersion: 1 } },
  );
  fs.appendFileSync(logFile, `${now.toISOString()} reset password of ${user.mobile} (${user.name})\n`);
  return { user, password };
}

module.exports = { resetPassword, findAccount, temporaryPassword, cleanMobile, LOG_FILE };
