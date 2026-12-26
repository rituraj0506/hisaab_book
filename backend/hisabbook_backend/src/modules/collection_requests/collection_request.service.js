/**
 * Collections by an employee (EMPLOYEE_PANEL_TRACKER.md, Features 4 and 5). A request gets its
 * own receipt number and waits for the lender; the loan, dashboard and reports do not change
 * until the lender approves it, which saves an ordinary payment.
 *
 * The same view of a request goes to the employee and the lender: never interest, principal, the split or what is left,
 * and that includes error messages.
 */
const mongoose = require('mongoose');
const ApiError = require('../../utils/ApiError');
const Borrower = require('../borrowers/borrower.model');
const Loan = require('../loans/loan.model');
const User = require('../users/user.model');
const ReceiptCounter = require('../payments/receipt_counter.model');
const { checkPayable, planPayment, savePayment } = require('../payments/payment.service');
const { todayInIndia } = require('../loans/loan.validation');
const { LOAN_KIND } = require('../loans/engine');
const { collectionRow } = require('../collections/collection.service');
const CollectionRequest = require('./collection_request.model');

const { REQUEST_STATUS } = CollectionRequest;
const PAGE = 50;

const toRupees = (paise) => paise / 100;
const parseDate = (ymd) => new Date(`${ymd}T00:00:00Z`);
const formatDate = (d) => d.toISOString().slice(0, 10);

/** Whose name goes on top of the receipt. */
async function lenderOf({ ownerId }) {
  const u = await User.findById(ownerId).select('name businessName mobile').lean();
  return { name: u.businessName || u.name, mobile: u.mobile };
}

function requestView(r, lender) {
  return {
    id: r._id.toString(),
    receiptNo: r.receiptNo,
    status: r.status,
    amount: toRupees(r.amountPaise),
    date: formatDate(r.date),
    mode: r.mode,
    purpose: r.purpose,
    note: r.note ?? null,
    reason: r.reason ?? null,
    createdAt: r.createdAt,
    employeeId: r.employeeId.toString(),
    employeeName: r.employeeName,
    borrower: { id: r.borrowerId.toString(), name: r.borrowerName, mobile: r.borrowerMobile },
    loan: { id: r.loanId.toString(), loanNumber: r.loanNumber, kind: r.loanKind },
    lender,
  };
}

/** The same Idempotency-Key must be the same collection, else the first would pass for this one. */
async function replay(user, existing, loanId, input) {
  const same = String(existing.loanId) === String(loanId)
    && existing.amountPaise === Math.round(input.amount * 100)
    && formatDate(existing.date) === input.date
    && existing.mode === input.mode
    && existing.purpose === input.purpose;
  if (!same) {
    throw ApiError.conflict(
      `A collection was already saved a moment ago (${existing.receiptNo}). Check My collections before collecting again.`,
      { code: 'COLLECTION_ALREADY_SAVED' },
    );
  }
  return { collection: requestView(existing, await lenderOf(user)), replayed: true };
}

const findByKey = (user, idempotencyKey) =>
  CollectionRequest.findOne({ employeeId: user.id, idempotencyKey }).lean();

/** Late and due today, on the employee's screen and in the checks. */
function dueNow(loan) {
  const today = todayInIndia();
  const row = collectionRow(loan, today, today);
  return row.overdue.amountPaise + row.dueToday.amountPaise;
}

/** Refuses what the lender could not approve, counting what already waits on this loan. */
function assertFits(loan, input, waitingPaise) {
  checkPayable(loan, input.date);
  // The due on the employee's screen does not go down until the lender approves, so the same EMI
  // could be collected twice and the second one would pay the next EMI. An advance is only taken
  // while nothing waits.
  if (waitingPaise > 0 && input.purpose === 'kisht') {
    if (waitingPaise + Math.round(input.amount * 100) > dueNow(loan)) {
      throw ApiError.conflict(
        `${toRupees(waitingPaise).toLocaleString('en-IN', { style: 'currency', currency: 'INR', minimumFractionDigits: 0 })} is already collected on this loan and waiting for approval. Together with it, this is more than what is due now. After your lender approves it, you can collect more.`,
        { code: 'ALREADY_COLLECTED' },
      );
    }
  }
  try {
    planPayment(loan, waitingPaise + Math.round(input.amount * 100), input.date, input.purpose);
  } catch (err) {
    if (!(err instanceof ApiError)) throw err;
    // The payment service's own message says how much is left: not for an employee.
    const what = input.purpose === 'penalty' ? 'the penalty due' : 'what is left to pay on this loan';
    const waiting = waitingPaise > 0 ? ', counting the collections waiting for approval' : '';
    throw ApiError.badRequest(`This is more than ${what}${waiting}. Check the amount.`);
  }
}

async function createRequest(user, loanId, input, { idempotencyKey } = {}) {
  if (idempotencyKey) {
    const existing = await findByKey(user, idempotencyKey);
    if (existing) return replay(user, existing, loanId, input);
  }
  const session = await mongoose.startSession();
  let saved;
  try {
    await session.withTransaction(async () => {
      const notMine = () => ApiError.notFound('This borrower is not assigned to you.');
      const loan = await Loan.findOne({ _id: loanId, ownerId: user.ownerId }).session(session).lean();
      if (!loan) throw notMine();
      const borrower = await Borrower.findOne({
        _id: loan.borrowerId, ownerId: user.ownerId, collectorId: user.id, archivedAt: null,
      }).select('name mobile').session(session).lean();
      if (!borrower) throw notMine();
      const employee = await User.findById(user.id).select('name').session(session).lean();

      // Taken first: two collections at once meet on this record, so the second one starts
      // again and counts the first.
      const receiptNo = await nextNumber(user.ownerId, session);
      const waiting = await CollectionRequest.find({
        ownerId: user.ownerId, loanId: loan._id, status: REQUEST_STATUS.PENDING, purpose: input.purpose,
      }).select('amountPaise').session(session).lean();
      assertFits(loan, input, waiting.reduce((t, r) => t + r.amountPaise, 0));

      [saved] = await CollectionRequest.create(
        [
          {
            ownerId: user.ownerId,
            employeeId: user.id,
            borrowerId: borrower._id,
            loanId: loan._id,
            employeeName: employee.name,
            borrowerName: borrower.name,
            borrowerMobile: borrower.mobile,
            loanNumber: loan.loanNumber,
            loanKind: loan.kind ?? LOAN_KIND.BYAJ,
            receiptNo,
            amountPaise: Math.round(input.amount * 100),
            date: parseDate(input.date),
            mode: input.mode,
            purpose: input.purpose,
            note: input.note || undefined,
            idempotencyKey,
          },
        ],
        { session },
      );
    });
  } catch (err) {
    if (idempotencyKey && err?.code === 11000 && err.keyPattern?.idempotencyKey) {
      return replay(user, await findByKey(user, idempotencyKey), loanId, input);
    }
    throw err;
  } finally {
    await session.endSession();
  }
  return { collection: requestView(saved.toObject(), await lenderOf(user)), replayed: false };
}

/** "C-0001": rolled back with the transaction, so a refused collection uses no number. */
async function nextNumber(ownerId, session) {
  const counter = await ReceiptCounter.findOneAndUpdate(
    { ownerId },
    { $inc: { collectionSeq: 1 } },
    { upsert: true, returnDocument: 'after', setDefaultsOnInsert: true, session },
  ).lean();
  return `C-${String(counter.collectionSeq).padStart(4, '0')}`;
}

/** The employee's own collections, newest first. `before`: the last id of the page before. */
async function listOwn(user, { status, before }) {
  const rows = await CollectionRequest.find({
    ownerId: user.ownerId,
    employeeId: user.id,
    ...(status ? { status } : {}),
    ...(before ? { _id: { $lt: before } } : {}),
  }).sort({ _id: -1 }).limit(PAGE + 1).lean();
  const items = rows.slice(0, PAGE);
  const lender = await lenderOf(user);
  return {
    items: items.map((r) => requestView(r, lender)),
    next: rows.length > PAGE ? items[items.length - 1]._id.toString() : null,
  };
}

/** Taken back by the employee; only while the lender has not decided. */
async function cancelOwn(user, requestId) {
  const mine = { _id: requestId, ownerId: user.ownerId, employeeId: user.id };
  // One step, so it cannot cross an approval at the same moment.
  const done = await CollectionRequest.findOneAndUpdate(
    { ...mine, status: REQUEST_STATUS.PENDING },
    { $set: { status: REQUEST_STATUS.CANCELLED, decidedAt: new Date() } },
    { returnDocument: 'after' },
  ).lean();
  if (done) return { collection: requestView(done, await lenderOf(user)) };
  const now = await CollectionRequest.findOne(mine).lean();
  if (!now) throw ApiError.notFound('Collection not found');
  throw ApiError.conflict(`This collection is already ${now.status}.`, { code: 'COLLECTION_DECIDED' });
}

/** For the home: collected today (waiting or approved), and everything that waits. */
async function ownTotals(user) {
  const today = parseDate(todayInIndia());
  const [r] = await CollectionRequest.aggregate([
    {
      $match: {
        ownerId: new mongoose.Types.ObjectId(user.ownerId),
        employeeId: new mongoose.Types.ObjectId(user.id),
        $or: [{ status: REQUEST_STATUS.PENDING }, { status: REQUEST_STATUS.APPROVED, date: today }],
      },
    },
    {
      $facet: {
        today: [{ $match: { date: today } }, { $group: { _id: null, n: { $sum: 1 }, paise: { $sum: '$amountPaise' } } }],
        waiting: [{ $match: { status: REQUEST_STATUS.PENDING } }, { $group: { _id: null, n: { $sum: 1 }, paise: { $sum: '$amountPaise' } } }],
      },
    },
  ]);
  const total = ([t]) => ({ count: t?.n ?? 0, amount: toRupees(t?.paise ?? 0) });
  return { collectedToday: total(r.today), waiting: total(r.waiting) };
}

/** Waiting on each loan (by any employee, so nobody collects twice): Map loanId -> { paise, penaltyPaise }. */
async function waitingByLoan(ownerId, loanIds) {
  const rows = await CollectionRequest.find({ ownerId, loanId: { $in: loanIds }, status: REQUEST_STATUS.PENDING })
    .select('loanId amountPaise purpose').lean();
  const out = new Map();
  for (const r of rows) {
    const t = out.get(String(r.loanId)) ?? { paise: 0, penaltyPaise: 0 };
    t.paise += r.amountPaise;
    if (r.purpose === 'penalty') t.penaltyPaise += r.amountPaise;
    out.set(String(r.loanId), t);
  }
  return out;
}

// ---------------------------------------------------------------------------
// The lender (Feature 5)
// ---------------------------------------------------------------------------

/**
 * How much of each waiting collection is more than what is due on its loan now: an advance, or a
 * typing mistake. As the loan stands today, so a payment the lender took meanwhile counts too.
 * Map request id -> paise.
 */
async function aboveDue(ownerId, requests) {
  const loanIds = [...new Set(requests.filter((r) => r.purpose === 'kisht').map((r) => String(r.loanId)))];
  const out = new Map();
  if (loanIds.length === 0) return out;
  const [loans, waiting] = await Promise.all([
    Loan.find({ ownerId, _id: { $in: loanIds } }).lean(),
    // All that waits on these loans, in the order it is approved, whatever the filter or page.
    CollectionRequest.find({ ownerId, loanId: { $in: loanIds }, status: REQUEST_STATUS.PENDING, purpose: 'kisht' })
      .select('loanId amountPaise').sort({ date: 1, _id: 1 }).lean(),
  ]);
  const due = new Map(loans.map((l) => [String(l._id), dueNow(l) + (l.pendingChargesPaise ?? 0)]));
  for (const r of waiting) {
    const left = due.get(String(r.loanId)) ?? 0;
    out.set(String(r._id), Math.max(0, r.amountPaise - left));
    due.set(String(r.loanId), Math.max(0, left - r.amountPaise));
  }
  return out;
}

/**
 * One status, a page at a time: waiting ones oldest first (the order to approve them in), the
 * others newest first. `waiting`: what each employee has to hand over, whatever the filter.
 */
async function listForLender(ownerId, { status, employeeId, loanId, cursor }) {
  const oldestFirst = status === REQUEST_STATUS.PENDING;
  const [rows, waiting, lender] = await Promise.all([
    CollectionRequest.find({
      ownerId,
      status,
      ...(employeeId ? { employeeId } : {}),
      ...(loanId ? { loanId } : {}),
      ...(cursor ? { _id: oldestFirst ? { $gt: cursor } : { $lt: cursor } } : {}),
    }).sort({ _id: oldestFirst ? 1 : -1 }).limit(PAGE + 1).lean(),
    CollectionRequest.aggregate([
      { $match: { ownerId: new mongoose.Types.ObjectId(String(ownerId)), status: REQUEST_STATUS.PENDING } },
      { $sort: { _id: 1 } },
      { $group: { _id: '$employeeId', name: { $last: '$employeeName' }, count: { $sum: 1 }, paise: { $sum: '$amountPaise' } } },
      { $sort: { name: 1, _id: 1 } },
    ]),
    lenderOf({ ownerId }),
  ]);
  const items = rows.slice(0, PAGE);
  const above = oldestFirst ? await aboveDue(ownerId, items) : new Map();
  return {
    items: items.map((r) => ({
      ...requestView(r, lender),
      ...(oldestFirst ? { aboveDue: toRupees(above.get(String(r._id)) ?? 0) } : {}),
    })),
    next: rows.length > PAGE ? items[items.length - 1]._id.toString() : null,
    waiting: waiting.map((w) => ({ employeeId: w._id.toString(), name: w.name, count: w.count, amount: toRupees(w.paise) })),
  };
}

/** For the lender's Home. */
async function waitingTotal(ownerId) {
  const [t] = await CollectionRequest.aggregate([
    { $match: { ownerId: new mongoose.Types.ObjectId(String(ownerId)), status: REQUEST_STATUS.PENDING } },
    { $group: { _id: null, n: { $sum: 1 }, paise: { $sum: '$amountPaise' } } },
  ]);
  return { count: t?.n ?? 0, amount: toRupees(t?.paise ?? 0) };
}

async function findForLender(ownerId, requestId, session) {
  const r = await CollectionRequest.findOne({ _id: requestId, ownerId }).session(session ?? null).lean();
  if (!r) throw ApiError.notFound('Collection not found');
  return r;
}

const alreadyDecided = (r) =>
  ApiError.conflict(`This collection is already ${r.status}.`, { code: 'COLLECTION_DECIDED' });

/** Why a collection can no longer be saved on its loan, for the lender. */
const cannotApprove = (why) =>
  ApiError.conflict(`This collection cannot be approved. ${why}`, { code: 'CANNOT_APPROVE' });

/** Payments of a loan are saved in date order, so an earlier collection has to go first. */
async function assertItsTurn(r, loan, session) {
  const last = loan.lastPaymentOn;
  if (last && r.date < last) {
    throw cannotApprove(
      `A payment dated ${formatDate(last)} is already saved on this loan, after this one (${formatDate(r.date)}). Undo that payment first, or reject this collection.`,
    );
  }
  const earlier = await CollectionRequest.findOne({
    ownerId: r.ownerId, loanId: r.loanId, status: REQUEST_STATUS.PENDING, date: { $lt: r.date }, _id: { $ne: r._id },
  }).sort({ date: 1, _id: 1 }).session(session).lean();
  if (earlier) {
    throw ApiError.conflict(
      `${earlier.receiptNo} (${formatDate(earlier.date)}) on this loan is earlier. Approve or reject it first.`,
      { code: 'EARLIER_COLLECTION_WAITING' },
    );
  }
}

/**
 * The lender has the money: saves the payment, on the day it was collected, and marks the
 * request, both or neither. Approving again gives the same answer and saves nothing.
 */
async function approveRequest(ownerId, requestId) {
  const r = await findForLender(ownerId, requestId);
  const done = async () => ({
    collection: requestView(await findForLender(ownerId, requestId), await lenderOf({ ownerId })),
  });
  if (r.status === REQUEST_STATUS.APPROVED) return done();
  if (r.status !== REQUEST_STATUS.PENDING) throw alreadyDecided(r);
  try {
    const { payment } = await savePayment(
      ownerId,
      r.loanId,
      { amount: toRupees(r.amountPaise), date: formatDate(r.date), mode: r.mode, purpose: r.purpose, note: r.note },
      {
        collectedBy: { employeeId: r.employeeId, name: r.employeeName, receiptNo: r.receiptNo },
        claim: async ({ loan, paymentId, session }) => {
          // First, so that of two approvals (or an approval and a rejection) only one goes on.
          const claimed = await CollectionRequest.updateOne(
            { _id: r._id, status: REQUEST_STATUS.PENDING },
            { $set: { status: REQUEST_STATUS.APPROVED, decidedAt: new Date(), paymentId } },
            { session },
          );
          if (claimed.matchedCount !== 1) throw alreadyDecided(await findForLender(ownerId, requestId, session));
          await assertItsTurn(r, loan, session);
        },
      },
    );
    return { ...(await done()), payment };
  } catch (err) {
    if (!(err instanceof ApiError)) throw err;
    if ((await findForLender(ownerId, requestId)).status === REQUEST_STATUS.APPROVED) return done();
    if (['COLLECTION_DECIDED', 'CANNOT_APPROVE', 'EARLIER_COLLECTION_WAITING'].includes(err.code)) throw err;
    // The loan is closed, or takes less than this by now; the amount itself cannot be changed.
    throw cannotApprove(`${err.message.replace(/ Enter ₹[\d.]+ or less\./, '')} Reject this collection.`);
  }
}

/** Nothing happens on the loan; the employee sees the reason. */
async function rejectRequest(ownerId, requestId, { reason }) {
  const done = await CollectionRequest.findOneAndUpdate(
    { _id: requestId, ownerId, status: REQUEST_STATUS.PENDING },
    { $set: { status: REQUEST_STATUS.REJECTED, reason, decidedAt: new Date() } },
    { returnDocument: 'after' },
  ).lean();
  if (!done) throw alreadyDecided(await findForLender(ownerId, requestId));
  return { collection: requestView(done, await lenderOf({ ownerId })) };
}

module.exports = {
  createRequest,
  listOwn,
  cancelOwn,
  ownTotals,
  waitingByLoan,
  listForLender,
  waitingTotal,
  approveRequest,
  rejectRequest,
};
