const crypto = require('crypto');

/** "Akf-4821-qzmw": easy to read out on the phone, random enough (10^4 × 26^4 ≈ 4.5 billion). */
function temporaryPassword() {
  const digits = String(crypto.randomInt(0, 10000)).padStart(4, '0');
  const letters = Array.from({ length: 4 }, () => String.fromCharCode(97 + crypto.randomInt(0, 26))).join('');
  return `Akf-${digits}-${letters}`;
}

module.exports = { temporaryPassword };
