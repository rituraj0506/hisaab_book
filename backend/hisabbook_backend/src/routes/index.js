const express = require('express');
const authRoutes = require('../modules/auth/auth.routes');
const userRoutes = require('../modules/users/user.routes');
const borrowerRoutes = require('../modules/borrowers/borrower.routes');
const loanRoutes = require('../modules/loans/loan.routes');
const paymentRoutes = require('../modules/payments/payment.routes');
const collectionRoutes = require('../modules/collections/collection.routes');
const dashboardRoutes = require('../modules/dashboard/dashboard.routes');
const employeeRoutes = require('../modules/employees/employee.routes');
const staffRoutes = require('../modules/staff/staff.routes');
const collectionRequestRoutes = require('../modules/collection_requests/collection_request.routes');
const reportRoutes = require('../modules/reports/report.routes');

// Everything here is mounted under /api/v1.
const router = express.Router();

router.use('/auth', authRoutes);
router.use('/users', userRoutes);
router.use('/borrowers', borrowerRoutes);
router.use('/loans', loanRoutes);
// /loans/:loanId/payments…, /loans/:loanId/transactions
router.use('/loans/:loanId', paymentRoutes);
// Late / due today / coming up across all open loans
router.use('/collections', collectionRoutes);
// Home screen numbers
router.use('/dashboard', dashboardRoutes);
// Kamai, Portfolio at Risk
router.use('/reports', reportRoutes);
// The lender's employees and their logins
router.use('/employees', employeeRoutes);
// What an employee sees: only their assigned borrowers
router.use('/staff', staffRoutes);
// Employees' collections for the lender to approve or reject
router.use('/collection-requests', collectionRequestRoutes);

// Not built yet: statements.

module.exports = router;
