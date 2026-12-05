const pino = require('pino');
const env = require('./env');

const logger = pino({
  level: env.isTest ? 'silent' : env.LOG_LEVEL,
  // Never write secrets or KYC numbers to the logs.
  redact: {
    paths: [
      'password',
      '*.password',
      'req.headers.authorization',
      '*.accessToken',
      '*.refreshToken',
      '*.aadhaar',
      '*.pan',
    ],
    censor: '[hidden]',
  },
});

module.exports = logger;
