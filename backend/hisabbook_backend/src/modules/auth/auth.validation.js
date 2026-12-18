const { z } = require('zod');

// Indian mobile: 10 digits starting 6-9. "+91 98765 43210" and "098765 43210" are accepted and cleaned.
const mobile = z
  .string({ error: 'Mobile number is required' })
  .transform((v) => v.replace(/[\s-]/g, '').replace(/^(\+91|91|0)(?=\d{10}$)/, ''))
  .pipe(z.string().regex(/^[6-9]\d{9}$/, 'Enter a valid 10-digit mobile number'));

const password = z
  .string({ error: 'Password is required' })
  .min(8, 'Password must be at least 8 characters')
  .max(72, 'Password must be at most 72 characters'); // bcrypt limit

const registerSchema = z.object({
  name: z.string({ error: 'Name is required' }).trim().min(2, 'Name is too short').max(100),
  mobile,
  password,
  businessName: z.string().trim().max(120).optional(),
});

const loginSchema = z.object({
  mobile,
  password: z.string({ error: 'Password is required' }).min(1, 'Password is required').max(72),
});

// Change password (owner, 18 Dec 2026): the current one, and a new one with the register rules.
const changePasswordSchema = z
  .object({
    currentPassword: z.string({ error: 'Current password is required' }).min(1, 'Current password is required').max(72),
    newPassword: password,
  })
  .refine((v) => v.currentPassword !== v.newPassword, {
    path: ['newPassword'],
    message: 'New password must be different from the current one',
  });

const refreshSchema = z.object({
  refreshToken: z.string({ error: 'refreshToken is required' }).min(1, 'refreshToken is required'),
});

module.exports = { mobile, registerSchema, loginSchema, refreshSchema, changePasswordSchema };
