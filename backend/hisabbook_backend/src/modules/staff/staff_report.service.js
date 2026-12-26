/**
 * Reports an employee can download (asked by the client, 26 Dec 2026): expected repayments, overdue
 * and penalty, with the lender's own maths, of the borrowers assigned to them only.
 *
 * Rows are built field by field, as in staff.service.js: no loan balance, no dealer ("Assigned
 * to"), no interest or principal. Dates stop at the end of this month: every EMI still to come,
 * added up, would be the total left on the loan (decision D4).
 */
const Borrower = require('../borrowers/borrower.model');
const ApiError = require('../../utils/ApiError');
const { TYPE, getStatement } = require('../reports/statement.service');
const { todayInIndia } = require('../loans/loan.validation');

const PERSON = ['borrower', 'mobile', 'address', 'loanNumber', 'kind', 'purpose', 'purposeOther', 'vehicleNumber'];
const PENALTY = ['total', 'paid', 'waived', 'left'];

/** What is sent for each report; a type not here cannot be asked for. */
const FIELDS = Object.freeze({
  [TYPE.EXPECTED]: {
    rows: [...PERSON, 'dueOn', 'kishtNo', 'due', 'paid', 'left'],
    totals: ['due', 'paid', 'left'],
  },
  [TYPE.OVERDUE]: {
    rows: [...PERSON, 'lateSince', 'days', 'lateCount', 'overdue'],
    totals: ['count', 'overdue'],
  },
  [TYPE.PENALTY]: {
    rows: [...PERSON, 'borrowerId', 'status', ...PENALTY],
    totals: ['customers', 'loans', ...PENALTY],
    customers: ['borrowerId', 'borrower', 'mobile', 'loans', ...PENALTY],
  },
});
const STAFF_REPORTS = Object.keys(FIELDS);

const pick = (from, fields) => Object.fromEntries(fields.map((f) => [f, from[f] ?? null]));

/** Last day of the month of "YYYY-MM-DD". */
function monthEnd(ymd) {
  const [y, m] = ymd.split('-').map(Number);
  return new Date(Date.UTC(y, m, 0)).toISOString().slice(0, 10);
}

/** GET /staff/reports?type=&from=&to=&scope=&show= */
async function getStaffReport(user, { type, from, to, scope, show }) {
  const last = monthEnd(todayInIndia());
  if (from && from > last) throw ApiError.badRequest('Choose dates up to the end of this month.');
  const borrowerIds = await Borrower.find({
    ownerId: user.ownerId, collectorId: user.id, archivedAt: null,
  }).distinct('_id');
  const s = await getStatement(
    user.ownerId,
    { type, from, to: to && to > last ? last : to, scope, show },
    { borrowerId: { $in: borrowerIds } },
  );
  const fields = FIELDS[type];
  return {
    type: s.type,
    asOf: s.asOf,
    from: s.from,
    to: s.to,
    ...(s.scope ? { scope: s.scope } : {}),
    ...(s.show ? { show: s.show } : {}),
    ...(fields.customers ? { customers: s.customers.map((c) => pick(c, fields.customers)) } : {}),
    rows: s.rows.map((r) => pick(r, fields.rows)),
    totals: pick(s.totals, fields.totals),
  };
}

module.exports = { STAFF_REPORTS, getStaffReport };
