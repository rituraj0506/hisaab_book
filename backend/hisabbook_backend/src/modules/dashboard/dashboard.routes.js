const express = require('express');
const { requireAuth } = require('../../middlewares/auth.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const controller = require('./dashboard.controller');

const router = express.Router();

router.use(asyncHandler(requireAuth));

// GET /dashboard (and /dashboard/summary, the path the app used before)
router.get('/', asyncHandler(controller.summary));
router.get('/summary', asyncHandler(controller.summary));

module.exports = router;
