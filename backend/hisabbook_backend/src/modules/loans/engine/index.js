/**
 * Loan maths engine: pure functions only (no database, no clock).
 * Money in integer paise, rates in basis points, dates as "YYYY-MM-DD".
 */
module.exports = {
  ...require('./money'),
  ...require('./dates'),
  ...require('./schedule'),
  ...require('./charges'),
  ...require('./byaj'),
  ...require('./allocation'),
  ...require('./penalty'),
};
