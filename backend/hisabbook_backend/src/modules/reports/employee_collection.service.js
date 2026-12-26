/**
 * Who collected how much (EMPLOYEE_PANEL_TRACKER.md, Feature 6), by the day the money was collected.
 *
 *  - received: payments saved on loans (undone ones left out), so all rows together are the
 *              collection report of the same dates. The employee is the one who collected, also
 *              after the borrower was moved. Payments the lender took are the lender's own row.
 *  - waiting / rejected: employees' collections that are not on a loan. Cancelled and undone ones
 *              are left out.
 */
const mongoose = require('mongoose');
const ApiError = require('../../utils/ApiError');
const Transaction = require('../transactions/transaction.model');
const CollectionRequest = require('../collection_requests/collection_request.model');
const userRepository = require('../users/user.repository');
const { todayInIndia } = require('../loans/loan.validation');

const { REQUEST_STATUS } = CollectionRequest;
const SELF = 'self'; // the lender
const ALL = 'all';

const toRupees = (paise) => paise / 100;
const ymdDate = (ymd) => new Date(`${ymd}T00:00:00Z`);
const formatDate = (d) => d.toISOString().slice(0, 10);

const zero = () => ({ count: 0, paise: 0 });
const emptyPerson = (id, name, active) => ({
  id, name, active, received: zero(), byMode: {}, waiting: zero(), rejected: zero(),
});

function add(total, { count, paise }) {
  total.count += count;
  total.paise += paise;
}

const amountView = ({ count, paise }) => ({ count, amount: toRupees(paise) });
const totalsView = (p) => ({
  received: amountView(p.received),
  byMode: Object.fromEntries(Object.entries(p.byMode).map(([mode, paise]) => [mode, toRupees(paise)])),
  waiting: amountView(p.waiting),
  rejected: amountView(p.rejected),
});

/** Mongo filters for the payments and the requests of `who` (undefined / all: everybody). */
function filters(ownerId, { from, to, who }) {
  const owner = new mongoose.Types.ObjectId(String(ownerId));
  const date = { $gte: ymdDate(from), $lte: ymdDate(to) };
  const one = who && who !== ALL && who !== SELF ? new mongoose.Types.ObjectId(who) : null;
  return {
    payments: {
      ownerId: owner,
      type: Transaction.TRANSACTION_TYPE.PAYMENT,
      reversedAt: null,
      date,
      ...(who === SELF ? { collectedBy: null } : {}),
      ...(one ? { 'collectedBy.employeeId': one } : {}),
    },
    // The lender has no requests.
    requests: who === SELF ? null : {
      ownerId: owner,
      status: { $in: [REQUEST_STATUS.PENDING, REQUEST_STATUS.REJECTED] },
      date,
      ...(one ? { employeeId: one } : {}),
    },
  };
}

async function people(employees, { payments, requests }, who) {
  const [paid, asked] = await Promise.all([
    Transaction.aggregate([
      { $match: payments },
      {
        $group: {
          _id: { employee: '$collectedBy.employeeId', mode: { $ifNull: ['$mode', 'cash'] } },
          name: { $last: '$collectedBy.name' },
          count: { $sum: 1 },
          paise: { $sum: '$amountPaise' },
        },
      },
    ]),
    requests
      ? CollectionRequest.aggregate([
          { $match: requests },
          {
            $group: {
              _id: { employee: '$employeeId', status: '$status' },
              name: { $last: '$employeeName' },
              count: { $sum: 1 },
              paise: { $sum: '$amountPaise' },
            },
          },
        ])
      : [],
  ]);
  const out = new Map();
  const of = (employeeId, name) => {
    const id = employeeId ? String(employeeId) : SELF;
    if (!out.has(id)) {
      const e = employees.get(id);
      out.set(id, emptyPerson(id === SELF ? null : id, e?.name ?? name ?? null, e?.active ?? id === SELF));
    }
    return out.get(id);
  };
  // Working employees and the lender are listed also with nothing collected.
  if (who === undefined || who === ALL) {
    for (const e of employees.values()) if (e.active) of(e.id);
    of(null);
  } else {
    of(who === SELF ? null : who);
  }
  for (const g of paid) {
    const p = of(g._id.employee, g.name);
    add(p.received, g);
    p.byMode[g._id.mode] = (p.byMode[g._id.mode] ?? 0) + g.paise;
  }
  for (const g of asked) {
    add(of(g._id.employee, g.name)[g._id.status === REQUEST_STATUS.PENDING ? 'waiting' : 'rejected'], g);
  }
  // Most collected first, then A–Z; the lender's own row last.
  return [...out.values()].sort((a, b) =>
    (a.id === null) - (b.id === null)
    || b.received.paise - a.received.paise
    || b.waiting.paise - a.waiting.paise
    || (a.name ?? '').toLowerCase().localeCompare((b.name ?? '').toLowerCase()));
}

/** Every payment and request behind the totals, oldest first. */
async function details(employees, { payments, requests }) {
  const [paid, asked] = await Promise.all([
    Transaction.find(payments)
      .select('date amountPaise mode purpose receiptNo collectedBy borrowerId loanId')
      .populate('borrowerId', 'name mobile')
      .populate('loanId', 'loanNumber')
      .lean(),
    requests ? CollectionRequest.find(requests).lean() : [],
  ]);
  const nameOf = (id, saved) => employees.get(String(id))?.name ?? saved;
  const rows = [
    ...paid.map((p) => ({
      id: p._id.toString(),
      status: 'received',
      date: formatDate(p.date),
      amount: toRupees(p.amountPaise),
      mode: p.mode ?? 'cash',
      purpose: p.purpose ?? null,
      // The receipt the borrower got: the employee's own (C-0001), or the lender's.
      receiptNo: p.collectedBy?.receiptNo ?? p.receiptNo ?? null,
      reason: null,
      employeeId: p.collectedBy?.employeeId?.toString() ?? null,
      employeeName: p.collectedBy ? nameOf(p.collectedBy.employeeId, p.collectedBy.name) : null,
      borrower: p.borrowerId?.name ?? '',
      mobile: p.borrowerId?.mobile ?? '',
      loanNumber: p.loanId?.loanNumber ?? '',
    })),
    ...asked.map((r) => ({
      id: r._id.toString(),
      status: r.status === REQUEST_STATUS.PENDING ? 'waiting' : 'rejected',
      date: formatDate(r.date),
      amount: toRupees(r.amountPaise),
      mode: r.mode,
      purpose: r.purpose,
      receiptNo: r.receiptNo,
      reason: r.reason ?? null,
      employeeId: r.employeeId.toString(),
      employeeName: nameOf(r.employeeId, r.employeeName),
      borrower: r.borrowerName,
      mobile: r.borrowerMobile,
      loanNumber: r.loanNumber,
    })),
  ];
  return rows.sort((a, b) => a.date.localeCompare(b.date) || a.id.localeCompare(b.id));
}

/**
 * GET /reports/employees?from=&to=&who=
 * who: none = totals only; "all" = with every payment; "self" (the lender) or an employee id =
 * only that person, with their payments.
 */
async function getEmployeeCollections(ownerId, { from, to, who }) {
  const employees = await userRepository.employeeNames(ownerId);
  if (who && who !== ALL && who !== SELF && !employees.has(who)) throw ApiError.notFound('Employee not found');
  const f = filters(ownerId, { from, to, who });
  const [list, rows] = await Promise.all([people(employees, f, who), who ? details(employees, f) : []]);
  const total = emptyPerson();
  for (const p of list) {
    for (const k of ['received', 'waiting', 'rejected']) add(total[k], p[k]);
    for (const [mode, paise] of Object.entries(p.byMode)) total.byMode[mode] = (total.byMode[mode] ?? 0) + paise;
  }
  return {
    asOf: todayInIndia(),
    from,
    to,
    people: list.map((p) => ({ id: p.id, name: p.name, active: p.active, ...totalsView(p) })),
    totals: totalsView(total),
    rows,
  };
}

module.exports = { ALL, SELF, getEmployeeCollections };
