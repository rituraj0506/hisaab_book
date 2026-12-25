const express = require('express');
const { z } = require('zod');
const { requireAuth, requireOwner } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const controller = require('./user.controller');

const router = express.Router();

const updateMeSchema = z
  .object({
    name: z.string().trim().min(2).max(100).optional(),
    businessName: z.string().trim().max(120).optional(),
  })
  .refine((v) => Object.keys(v).length > 0, { message: 'Nothing to update' });

router.use(requireAuth);
router.get('/me', asyncHandler(controller.getMe));
// An employee's name is kept by the lender (it is printed on receipts).
router.patch('/me', requireOwner, validate({ body: updateMeSchema }), asyncHandler(controller.updateMe));

module.exports = router;
