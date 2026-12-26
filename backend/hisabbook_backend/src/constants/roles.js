// Lenders (owners) and their employees have accounts; borrowers never log in.
const ROLES = Object.freeze({
  OWNER: 'owner',
  EMPLOYEE: 'employee', // works for the lender in user.ownerId
});

const USER_STATUS = Object.freeze({
  ACTIVE: 'active',
  DISABLED: 'disabled',
});

// What the lender can switch on or off per employee, and what a new employee starts with.
const DEFAULT_PERMISSIONS = Object.freeze({
  overview: true,
  collectPayment: true,
  overdue: true,
  addBorrower: false,
  downloadReports: false,
});

/** An employee's switches (only the known ones); one never set has its starting value. */
const permissionsOf = (user) =>
  Object.fromEntries(Object.entries(DEFAULT_PERMISSIONS).map(([k, start]) => [k, user.permissions?.[k] ?? start]));

module.exports = { ROLES, USER_STATUS, DEFAULT_PERMISSIONS, permissionsOf };
