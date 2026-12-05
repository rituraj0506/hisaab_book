const crypto = require('crypto');

// No 0/O/1/I so numbers are easy to read out over the phone.
const ALPHABET = '23456789ABCDEFGHJKLMNPQRSTUVWXYZ';

/** Short human-readable id, e.g. generateCode('LN') -> "LN-7K3F9Q". */
function generateCode(prefix, length = 6) {
  const bytes = crypto.randomBytes(length);
  let code = '';
  for (let i = 0; i < length; i += 1) {
    code += ALPHABET[bytes[i] % ALPHABET.length];
  }
  return `${prefix}-${code}`;
}

/** Random opaque token id (used as the refresh-token jti). */
function generateTokenId() {
  return crypto.randomBytes(24).toString('hex');
}

/** SHA-256 hex digest; refresh token ids are stored only as hashes. */
function sha256(value) {
  return crypto.createHash('sha256').update(value).digest('hex');
}

module.exports = { generateCode, generateTokenId, sha256 };
