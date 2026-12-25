const { z } = require('zod');
const { mobile } = require('../auth/auth.validation');
const { objectId } = require('../borrowers/borrower.validation');
const { DEFAULT_PERMISSIONS } = require('../../constants/roles');
const { isValidDate } = require('../loans/engine');

const name = z.string({ error: 'Name is required' }).trim().min(2, 'Name is too short').max(100, 'Name is too long');
const designation = z.string().trim().max(60, 'Designation: at most 60 letters');
const address = z.string().trim().max(300, 'Address: at most 300 letters');
// Only the switches sent are changed.
const permissions = z.object(
  Object.fromEntries(Object.keys(DEFAULT_PERMISSIONS).map((k) => [k, z.boolean().optional()])),
);
const joinedOn = z.string().refine(isValidDate, 'Joining date: use a real date, YYYY-MM-DD');

const createEmployeeSchema = z.object({
  name,
  mobile, // the login id
  designation: designation.optional(),
  address: address.optional(),
  joinedOn: joinedOn.optional(),
  permissions: permissions.optional(),
});

// null (or blank text) removes an optional field.
const updateEmployeeSchema = z
  .object({
    name: name.optional(),
    mobile: mobile.optional(),
    designation: designation.nullable().optional(),
    address: address.nullable().optional(),
    joinedOn: joinedOn.nullable().optional(),
    permissions: permissions.optional(),
  })
  .refine((v) => Object.keys(v).length > 0, { message: 'Nothing to update' });

const employeeIdParams = z.object({ employeeId: objectId('employee id') });

const MAX_ASSIGN = 500; // per call; the app sends more in parts

const assignSchema = z.object({
  borrowerIds: z
    .array(objectId('borrower id'))
    .min(1, 'Choose at least one borrower')
    .max(MAX_ASSIGN, `At most ${MAX_ASSIGN} borrowers at a time`)
    .transform((ids) => [...new Set(ids)]),
  employeeId: objectId('employee id').nullable(), // null = nobody
});

module.exports = { assignSchema, createEmployeeSchema, updateEmployeeSchema, employeeIdParams };
