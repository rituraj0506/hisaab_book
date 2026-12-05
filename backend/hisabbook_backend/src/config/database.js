const mongoose = require('mongoose');
const env = require('./env');
const logger = require('./logger');

mongoose.set('strictQuery', true);

async function connectDatabase(uri = env.MONGODB_URI) {
  await mongoose.connect(uri, {
    maxPoolSize: 20,
    serverSelectionTimeoutMS: 10000,
  });
  logger.info({ db: mongoose.connection.name }, 'MongoDB connected');
}

async function disconnectDatabase() {
  await mongoose.disconnect();
}

/** "connected" | "disconnected" | "connecting" | "disconnecting" */
function databaseState() {
  const states = ['disconnected', 'connected', 'connecting', 'disconnecting'];
  return states[mongoose.connection.readyState] || 'unknown';
}

module.exports = { connectDatabase, disconnectDatabase, databaseState };
