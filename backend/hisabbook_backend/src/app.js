const express = require('express');
const helmet = require('helmet');
const cors = require('cors');
const env = require('./config/env');
const { databaseState } = require('./config/database');
const { apiLimiter } = require('./middlewares/rate_limit.middleware');
const notFound = require('./middlewares/not_found.middleware');
const errorHandler = require('./middlewares/error.middleware');
const apiRoutes = require('./routes');

const app = express();

app.disable('x-powered-by');
app.set('trust proxy', 1); // behind Render's proxy, so rate limits see the real client IP

app.use(helmet());
app.use(
  cors({
    // Mobile apps send no Origin header; browsers are limited to CORS_ORIGINS.
    origin: (origin, callback) => {
      if (!origin || env.corsOrigins.includes(origin)) return callback(null, true);
      return callback(null, false);
    },
  }),
);
app.use(express.json({ limit: '100kb' }));

app.get('/health', (req, res) => {
  const db = databaseState();
  res.status(db === 'connected' ? 200 : 503).json({
    success: db === 'connected',
    status: db === 'connected' ? 'ok' : 'degraded',
    database: db,
    uptimeSeconds: Math.round(process.uptime()),
  });
});

app.use('/api/v1', apiLimiter, apiRoutes);

app.use(notFound);
app.use(errorHandler);

module.exports = app;
