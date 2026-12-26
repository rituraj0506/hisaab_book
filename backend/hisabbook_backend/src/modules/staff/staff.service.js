/**
 * What an employee sees (EMPLOYEE_PANEL_TRACKER.md, Feature 3): only the borrowers assigned to
 * them, and what is to be collected. The numbers come from the same maths as the lender's
 * collections and loan screens.
 *
 * Every answer is built field by field here (never by spreading a borrower or a loan), because an
 * employee must never get interest, principal, profit, charges, the total left, Aadhaar, PAN or
 * the lender's notes: not on screen, and not in the data sent to the phone.
 */
const Borrower = require('../borrowers/borrower.model');
const borrowerRepository = require('../borrowers/borrower.repository');
const Loan = require('../loans/loan.model');
const ApiError = require('../../utils/ApiError');
const { LOAN_STATUS } = require('../../constants/loan_status');
const { todayInIndia } = require('../loans/loan.validation');
const { LOAN_KIND, addDays } = require('../loans/engine');
const { collectionRow } = require('../collections/collection.service');
const { duesOf } = require('../collections/dues.service');
const { ownTotals, waitingByLoan } = require('../collection_requests/collection_request.service');

const VIEW = Object.freeze({ ALL: 'all', TODAY: 'today', OVERDUE: 'overdue' });

const toRupees = (paise) => paise / 100;
const sum = (rows, pick) => rows.reduce((t, r) => t + pick(r), 0);
const byName = (a, b) => a.name.toLowerCase().localeCompare(b.name.toLowerCase()) || a.id.localeCompare(b.id);

/** This employee's borrowers right now: one moved to somebody else is gone at once. */
const assigned = (user) => ({ ownerId: user.ownerId, collectorId: user.id, archivedAt: null });

/** Open loans of the borrowers: [{ loan (as saved), row (collection numbers) }]. */
async function openLoans(user, borrowerIds, today) {
  const loans = await Loan.find({
    ownerId: user.ownerId,
    status: LOAN_STATUS.ACTIVE,
    borrowerId: { $in: borrowerIds },
  }).sort({ _id: -1 }).lean();
  return loans.map((loan) => ({ loan, row: collectionRow(loan, today, today) }));
}

function borrowerItem(b, loans, waiting) {
  const rows = loans.map((l) => l.row);
  const next = rows.map((r) => r.loan.nextDue?.dueOn).filter(Boolean).sort()[0];
  return {
    id: b._id.toString(),
    name: b.name,
    mobile: b.mobile,
    village: b.address?.city ?? b.address?.line ?? null,
    openLoans: rows.length,
    dueToday: toRupees(sum(rows, (r) => r.dueToday.amountPaise)),
    late: {
      amount: toRupees(sum(rows, (r) => r.overdue.amountPaise)),
      count: sum(rows, (r) => r.overdue.count),
      days: Math.max(0, ...rows.map((r) => r.overdue.days)),
    },
    penaltyDue: toRupees(sum(rows, (r) => r.penaltyPaise)),
    nextDueOn: next ?? null,
    // Already collected, not approved yet (not taken off the amounts above).
    waiting: toRupees(sum(loans, (l) => waiting.get(String(l.loan._id))?.paise ?? 0)),
  };
}

async function allItems(user) {
  const today = todayInIndia();
  const borrowers = await Borrower.find(assigned(user)).select('name mobile address').lean();
  const loans = await openLoans(user, borrowers.map((b) => b._id), today);
  const waiting = await waitingByLoan(user.ownerId, loans.map((l) => l.loan._id));
  const byBorrower = new Map(borrowers.map((b) => [String(b._id), []]));
  for (const l of loans) byBorrower.get(String(l.loan.borrowerId)).push(l);
  return { today, items: borrowers.map((b) => borrowerItem(b, byBorrower.get(String(b._id)), waiting)) };
}

/** The employee's home: their switches, and the totals when Overview is on. */
async function getHome(user) {
  const [{ today, items }, own] = await Promise.all([allItems(user), ownTotals(user)]);
  const total = (list, pick) => ({
    count: list.length, // borrowers
    amount: toRupees(sum(list, (i) => Math.round(pick(i) * 100))),
  });
  return {
    asOf: today,
    permissions: user.permissions,
    borrowers: items.length,
    waiting: own.waiting, // own collections the lender has not decided yet
    overview: user.permissions.overview
      ? {
          dueToday: total(items.filter((i) => i.dueToday > 0), (i) => i.dueToday),
          late: total(items.filter((i) => i.late.amount > 0), (i) => i.late.amount),
          collectedToday: own.collectedToday,
        }
      : null,
  };
}

/** all: A to Z; today: something due today; overdue: something late, most days late first. */
async function listBorrowers(user, { view }) {
  const { today, items } = await allItems(user);
  const list = {
    [VIEW.ALL]: () => items.sort(byName),
    [VIEW.TODAY]: () => items.filter((i) => i.dueToday > 0).sort(byName),
    [VIEW.OVERDUE]: () =>
      items.filter((i) => i.late.amount > 0)
        .sort((a, b) => b.late.days - a.late.days || b.late.amount - a.late.amount || byName(a, b)),
  }[view]();
  return { asOf: today, view, items: list };
}

function loanItem({ loan, row }, today, waiting) {
  const l = row.loan;
  const byaj = l.kind === LOAN_KIND.BYAJ;
  return {
    id: l.id,
    loanNumber: l.loanNumber,
    kind: l.kind,
    frequency: l.frequency ?? null,
    // What one instalment is; never how many are left (that would give the total left).
    emiAmount: byaj ? l.nextDue?.amount ?? 0 : l.installmentAmount,
    dueToday: toRupees(row.dueToday.amountPaise),
    nextDue: l.nextDue ? { dueOn: l.nextDue.dueOn, amount: l.nextDue.amount } : null,
    late: { amount: toRupees(row.overdue.amountPaise), count: row.overdue.count, days: row.overdue.days },
    // Each late EMI; old byaj loans have only the total above.
    lateEmis: byaj
      ? []
      : duesOf(loan, null, addDays(today, -1), today).map((d) => ({ dueOn: d.dueOn, amount: toRupees(d.leftPaise) })),
    penaltyDue: toRupees(row.penaltyPaise),
    // Already collected, not approved yet (not taken off the amounts above).
    waiting: toRupees(waiting?.paise ?? 0),
    waitingPenalty: toRupees(waiting?.penaltyPaise ?? 0), // the part of it that is penalty
    // The earliest day a collection can have.
    collectFrom: (loan.lastPaymentOn ?? loan.startDate).toISOString().slice(0, 10),
  };
}

async function getBorrower(user, borrowerId) {
  const b = await Borrower.findOne({ ...assigned(user), _id: borrowerId }).select('name mobile address').lean();
  if (!b) throw ApiError.notFound('This borrower is not assigned to you.');
  const today = todayInIndia();
  const loans = await openLoans(user, [b._id], today);
  const waiting = await waitingByLoan(user.ownerId, loans.map((l) => l.loan._id));
  const a = b.address ?? {};
  return {
    ...borrowerItem(b, loans, waiting),
    canCollect: user.permissions.collectPayment,
    address: {
      line: a.line ?? null,
      landmark: a.landmark ?? null,
      city: a.city ?? null,
      district: a.district ?? null,
      state: a.state ?? null,
      pincode: a.pincode ?? null,
    },
    loans: loans.map((l) => loanItem(l, today, waiting.get(String(l.loan._id)))),
  };
}

const alreadySaved = (what) =>
  ApiError.conflict(`A borrower with this ${what} number is already saved. Ask your lender.`, {
    code: 'BORROWER_EXISTS',
  });

/**
 * A new borrower, saved at once and given to this employee (decision D8). The employee is never
 * told who already has a number, or that they were deleted: only that the number is in use.
 * Aadhaar / PAN: refused. Mobile: families share one, so `confirmNew` goes on.
 */
async function addBorrower(user, { confirmNew, ...data }) {
  for (const [field, label] of [['aadhaar', 'Aadhaar'], ['pan', 'PAN']]) {
    if (data[field] && (await borrowerRepository.isUsed(user.ownerId, field, data[field]))) {
      throw alreadySaved(label);
    }
  }
  if (!confirmNew && (await borrowerRepository.isUsed(user.ownerId, 'mobile', data.mobile))) {
    throw ApiError.conflict('A borrower with this mobile number is already saved.', {
      code: 'BORROWER_MOBILE_EXISTS',
    });
  }
  try {
    const b = await borrowerRepository.create(user.ownerId, {
      ...data,
      collectorId: user.id,
      addedBy: user.id,
    });
    return await getBorrower(user, b._id);
  } catch (err) {
    // Saved by somebody else at the same moment.
    if (err.code === 11000) throw alreadySaved(err.keyPattern?.pan ? 'PAN' : 'Aadhaar');
    throw err;
  }
}

module.exports = { VIEW, getHome, listBorrowers, getBorrower, addBorrower };
