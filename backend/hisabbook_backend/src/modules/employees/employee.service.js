/**
 * Employees of a lender (trackers/working_on/EMPLOYEE_PANEL_TRACKER.md, Feature 1).
 * An employee is a user with role "employee" and the lender's id in ownerId. They log in with
 * their mobile and a temporary password, shown to the lender once (stored only as a hash), and
 * must set their own password first. Employees are disabled, never deleted, so what they
 * collected keeps their name.
 */
const bcrypt = require('bcrypt');
const User = require('../users/user.model');
const userRepository = require('../users/user.repository');
const borrowerRepository = require('../borrowers/borrower.repository');
const Borrower = require('../borrowers/borrower.model');
const ApiError = require('../../utils/ApiError');
const { temporaryPassword } = require('../../utils/temporary_password');
const { ROLES, USER_STATUS, permissionsOf } = require('../../constants/roles');
const { BCRYPT_ROUNDS } = require('../auth/auth.service');
const { todayInIndia } = require('../loans/loan.validation');
const { openLoanRows } = require('../collections/collection.service');
const { BUCKETS, bucketOf } = require('../reports/par.service');

const formatDate = (d) => (d ? d.toISOString().slice(0, 10) : null);
const parseDate = (ymd) => new Date(`${ymd}T00:00:00Z`);

function toEmployee(u, counts) {
  return {
    id: u._id.toString(),
    name: u.name,
    mobile: u.mobile,
    designation: u.designation ?? null,
    address: u.address ?? null,
    joinedOn: formatDate(u.joinedOn),
    active: u.status === USER_STATUS.ACTIVE,
    // Still on the temporary password: has not finished the first login.
    mustChangePassword: Boolean(u.mustChangePassword),
    permissions: permissionsOf(u),
    borrowers: counts?.get(u._id.toString()) ?? 0,
    lastLoginAt: u.lastLoginAt ?? null,
    createdAt: u.createdAt,
  };
}

/** Only this lender's employees; anyone else is "not found". */
const mine = (ownerId, employeeId) => ({ _id: employeeId, ownerId, role: ROLES.EMPLOYEE });

async function checkMobileFree(ownerId, mobile, exceptId) {
  const user = await userRepository.findByMobile(mobile);
  if (!user || String(user._id) === String(exceptId)) return;
  if (String(user.ownerId) === String(ownerId)) {
    throw ApiError.conflict(
      `${user.name} is already your employee with this mobile number. Use Reset password there to share the login again.`,
      { code: 'EMPLOYEE_EXISTS' },
    );
  }
  throw ApiError.conflict('This mobile number already has an account. Use another number.', { code: 'MOBILE_TAKEN' });
}

async function newPassword() {
  const password = temporaryPassword();
  return { password, passwordHash: await bcrypt.hash(password, BCRYPT_ROUNDS) };
}

async function createEmployee(ownerId, input) {
  await checkMobileFree(ownerId, input.mobile);
  const { password, passwordHash } = await newPassword();
  const user = await User.create({
    name: input.name,
    mobile: input.mobile,
    designation: input.designation || undefined,
    address: input.address || undefined,
    joinedOn: input.joinedOn ? parseDate(input.joinedOn) : undefined,
    role: ROLES.EMPLOYEE,
    permissions: input.permissions,
    ownerId,
    passwordHash,
    mustChangePassword: true,
  });
  return { employee: toEmployee(user), password };
}

/** Active ones first, then A–Z; and how many borrowers nobody collects from. */
async function listEmployees(ownerId) {
  const [users, counts] = await Promise.all([
    User.find({ ownerId, role: ROLES.EMPLOYEE }).lean(),
    borrowerRepository.countByCollector(ownerId),
  ]);
  const items = users
    .map((u) => toEmployee(u, counts))
    .sort((a, b) => b.active - a.active || a.name.toLowerCase().localeCompare(b.name.toLowerCase()));
  return { items, unassigned: counts.get('none') ?? 0 };
}

async function getEmployee(ownerId, employeeId) {
  const user = await User.findOne(mine(ownerId, employeeId)).lean();
  if (!user) throw ApiError.notFound('Employee not found');
  return toEmployee(user, await borrowerRepository.countByCollector(ownerId));
}

async function change(ownerId, employeeId, update) {
  const user = await User.findOneAndUpdate(mine(ownerId, employeeId), update, {
    returnDocument: 'after',
    runValidators: true,
  }).lean();
  if (!user) throw ApiError.notFound('Employee not found');
  return toEmployee(user, await borrowerRepository.countByCollector(ownerId));
}

async function updateEmployee(ownerId, employeeId, { permissions, ...input }) {
  await getEmployee(ownerId, employeeId); // 404 before anything about the mobile is said
  if (input.mobile) await checkMobileFree(ownerId, input.mobile, employeeId);
  const $set = {};
  const $unset = {};
  for (const [k, on] of Object.entries(permissions ?? {})) {
    if (on !== undefined) $set[`permissions.${k}`] = on;
  }
  for (const [field, value] of Object.entries(input)) {
    if (value === null || value === '') $unset[field] = 1;
    else $set[field] = field === 'joinedOn' ? parseDate(value) : value;
  }
  return change(ownerId, employeeId, { $set, $unset });
}

// Logged out of every phone at once: sessions gone, and older access tokens refused.
const LOG_OUT = { $inc: { tokenVersion: 1 } };

function setActive(ownerId, employeeId, active) {
  return change(
    ownerId,
    employeeId,
    active
      ? { $set: { status: USER_STATUS.ACTIVE } }
      : { ...LOG_OUT, $set: { status: USER_STATUS.DISABLED, refreshSessions: [] } },
  );
}

async function resetPassword(ownerId, employeeId) {
  const { password, passwordHash } = await newPassword();
  const employee = await change(ownerId, employeeId, {
    ...LOG_OUT,
    $set: { passwordHash, mustChangePassword: true, refreshSessions: [] },
  });
  return { employee, password };
}

/**
 * Gives borrowers (with all their loans) to one employee, or to nobody (employeeId null). A
 * borrower has one employee at a time, so one already with somebody else is moved. All must be
 * this lender's live borrowers, otherwise nothing changes. The borrower's history keeps who had
 * them and when. Sending the same again changes nothing.
 */
async function assignBorrowers(ownerId, { borrowerIds, employeeId }) {
  const names = await userRepository.employeeNames(ownerId);
  const employee = employeeId ? names.get(String(employeeId)) : null;
  if (employeeId && !employee) throw ApiError.notFound('Employee not found');
  if (employee && !employee.active) {
    throw ApiError.conflict(`${employee.name}'s login is turned off. Turn it on first, or choose someone else.`, {
      code: 'EMPLOYEE_OFF',
    });
  }
  const borrowers = await borrowerRepository.collectorsOf(ownerId, borrowerIds);
  if (borrowers.length !== borrowerIds.length) {
    throw ApiError.notFound('Some borrowers are no longer in your list. Load the list again.');
  }
  const at = new Date();
  const to = employee?.name ?? null;
  const items = borrowers
    .filter((b) => String(b.collectorId ?? '') !== String(employeeId ?? ''))
    .map((b) => ({
      id: b._id,
      history: {
        action: 'updated',
        at,
        changes: [{ field: 'collector', from: names.get(String(b.collectorId))?.name ?? null, to }],
      },
    }));
  if (items.length) await borrowerRepository.setCollector(ownerId, employeeId, items);
  return { changed: items.length };
}

/**
 * Late borrowers by days late, to give a section (31–60, 61–90 …) to an employee (Feature 7).
 * A borrower goes to one employee with all their loans, so they are in one section only: that of
 * their most late loan. The late amount is of all their loans, as the employee sees it.
 */
async function lateBorrowers(ownerId) {
  const today = todayInIndia();
  const rows = (await openLoanRows(ownerId, today, today)).filter((r) => r.loan.daysOverdue > 0 && r.loan.borrower);
  const late = new Map();
  for (const { loan, overdue } of rows) {
    const b = late.get(loan.borrower.id) ?? { days: 0, paise: 0, loans: 0 };
    b.days = Math.max(b.days, loan.daysOverdue);
    b.paise += overdue.amountPaise;
    b.loans += 1;
    late.set(loan.borrower.id, b);
  }
  const [borrowers, names] = await Promise.all([
    Borrower.find({ ownerId, _id: { $in: [...late.keys()] }, archivedAt: null })
      .select('name mobile address collectorId').lean(),
    userRepository.employeeNames(ownerId),
  ]);
  const items = borrowers.map((b) => {
    const l = late.get(b._id.toString());
    return {
      id: b._id.toString(),
      name: b.name,
      mobile: b.mobile,
      village: b.address?.city ?? b.address?.line ?? null,
      bucket: bucketOf(l.days).key,
      days: l.days,
      lateAmount: l.paise / 100,
      lateLoans: l.loans,
      collector: names.get(String(b.collectorId)) ?? null,
    };
  }).sort((a, b) => b.days - a.days || b.lateAmount - a.lateAmount || a.id.localeCompare(b.id));
  return {
    asOf: today,
    buckets: BUCKETS.filter((b) => b.from > 0).map(({ key, label }) => ({ key, label })),
    items,
  };
}

module.exports = {
  lateBorrowers,
  assignBorrowers, createEmployee, listEmployees, getEmployee, updateEmployee, setActive, resetPassword };
