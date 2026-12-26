const express = require('express');
const { requireAuth, requireOwner } = require('../../middlewares/auth.middleware');
const validate = require('../../middlewares/validate.middleware');
const asyncHandler = require('../../utils/asyncHandler');
const ApiResponse = require('../../utils/ApiResponse');
const service = require('./employee.service');
const { assignSchema, createEmployeeSchema, updateEmployeeSchema, employeeIdParams } = require('./employee.validation');

const router = express.Router();

// The lender manages employees; an employee never can.
router.use(asyncHandler(requireAuth), requireOwner);

// Answers with the temporary password: the only time it is shown.
router.post(
  '/',
  validate({ body: createEmployeeSchema }),
  asyncHandler(async (req, res) => {
    const data = await service.createEmployee(req.user.id, req.valid.body);
    return ApiResponse.created(res, data, 'Employee added');
  }),
);
router.get(
  '/',
  asyncHandler(async (req, res) => ApiResponse.ok(res, await service.listEmployees(req.user.id))),
);
// Give borrowers to an employee (employeeId null: to nobody).
router.post(
  '/assign',
  validate({ body: assignSchema }),
  asyncHandler(async (req, res) => {
    const data = await service.assignBorrowers(req.user.id, req.valid.body);
    return ApiResponse.ok(res, data, 'Borrowers assigned');
  }),
);
// Late borrowers by days late, to give a section to an employee.
router.get(
  '/late-borrowers',
  asyncHandler(async (req, res) => ApiResponse.ok(res, await service.lateBorrowers(req.user.id))),
);
router.get(
  '/:employeeId',
  validate({ params: employeeIdParams }),
  asyncHandler(async (req, res) =>
    ApiResponse.ok(res, { employee: await service.getEmployee(req.user.id, req.valid.params.employeeId) })),
);
router.patch(
  '/:employeeId',
  validate({ params: employeeIdParams, body: updateEmployeeSchema }),
  asyncHandler(async (req, res) => {
    const employee = await service.updateEmployee(req.user.id, req.valid.params.employeeId, req.valid.body);
    return ApiResponse.ok(res, { employee }, 'Employee updated');
  }),
);
router.post(
  '/:employeeId/disable',
  validate({ params: employeeIdParams }),
  asyncHandler(async (req, res) => {
    const employee = await service.setActive(req.user.id, req.valid.params.employeeId, false);
    return ApiResponse.ok(res, { employee }, 'Login turned off');
  }),
);
router.post(
  '/:employeeId/enable',
  validate({ params: employeeIdParams }),
  asyncHandler(async (req, res) => {
    const employee = await service.setActive(req.user.id, req.valid.params.employeeId, true);
    return ApiResponse.ok(res, { employee }, 'Login turned on');
  }),
);
router.post(
  '/:employeeId/reset-password',
  validate({ params: employeeIdParams }),
  asyncHandler(async (req, res) => {
    const data = await service.resetPassword(req.user.id, req.valid.params.employeeId);
    return ApiResponse.ok(res, data, 'New temporary password made');
  }),
);

module.exports = router;
