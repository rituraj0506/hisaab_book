// Runs before every test file (jest "setupFiles"), before the app is loaded.
// Fixed test values; the real .env is never used for tests.
process.env.NODE_ENV = 'test';
process.env.MONGODB_URI = 'mongodb://in-memory-test-db'; // replaced by mongodb-memory-server
process.env.JWT_ACCESS_SECRET = 'test-access-secret-0123456789abcdefghijklmnop';
process.env.JWT_REFRESH_SECRET = 'test-refresh-secret-0123456789abcdefghijklmnop';
process.env.JWT_ACCESS_EXPIRES_IN = '15m';
process.env.JWT_REFRESH_EXPIRES_IN = '30d';
process.env.LOG_LEVEL = 'silent';
