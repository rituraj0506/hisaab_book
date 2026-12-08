const mongoose = require('mongoose');
const Loan = require('./loan.model');
const LoanCounter = require('./loan_counter.model');
const { LOAN_STATUS } = require('../../constants/loan_status');

const LOAN_NUMBER_PREFIX = 'Loan-';
const escapeRegex = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

// Every query here takes ownerId, so one lender can never reach another's loans.
const loanRepository = {
  create(data) {
    return Loan.create(data);
  },

  /** Takes back a loan made a moment ago whose borrower was deleted meanwhile. */
  removeJustCreated(ownerId, loanId) {
    return Loan.deleteOne({ _id: loanId, ownerId });
  },

  findOne(ownerId, loanId) {
    return Loan.findOne({ _id: loanId, ownerId }).populate('borrowerId', 'name mobile').lean();
  },

  findByIdempotencyKey(ownerId, idempotencyKey) {
    return Loan.findOne({ ownerId, idempotencyKey }).populate('borrowerId', 'name mobile').lean();
  },

  loanNumberTaken(ownerId, loanNumber) {
    return Loan.exists({ ownerId, loanNumber });
  },

  /** Next "Loan-N" for this owner (atomic, so two phones never get the same number). */
  async takeNextLoanNumber(ownerId) {
    const counter = await LoanCounter.findOneAndUpdate(
      { ownerId },
      { $inc: { seq: 1 } },
      { upsert: true, returnDocument: 'after', setDefaultsOnInsert: true },
    ).lean();
    return `${LOAN_NUMBER_PREFIX}${counter.seq}`;
  },

  /** The number the next loan will probably get (for the form; not reserved). */
  async peekNextLoanNumber(ownerId) {
    const counter = await LoanCounter.findOne({ ownerId }).lean();
    let seq = (counter?.seq ?? 0) + 1;
    // Skip numbers the lender already typed by hand.
    while (await Loan.exists({ ownerId, loanNumber: `${LOAN_NUMBER_PREFIX}${seq}` })) seq += 1;
    return `${LOAN_NUMBER_PREFIX}${seq}`;
  },

  /**
   * Newest first. Returns limit + 1 rows so the caller knows if there is a next page.
   * `search`: loan number contains it, or the borrower is one of `searchBorrowerIds`.
   */
  list(ownerId, { status, borrowerId, limit, cursor, search, searchBorrowerIds = [] }) {
    const filter = { ownerId };
    if (status) filter.status = status;
    if (borrowerId) filter.borrowerId = borrowerId;
    if (cursor) filter._id = { $lt: cursor };
    if (search) {
      filter.$or = [
        { loanNumber: new RegExp(escapeRegex(search), 'i') },
        { borrowerId: { $in: searchBorrowerIds } },
      ];
    }
    return Loan.find(filter)
      .sort({ _id: -1 })
      .limit(limit + 1)
      .populate('borrowerId', 'name mobile')
      .lean();
  },

  /** { active: n, closed: n } for the list tabs. */
  async countByStatus(ownerId) {
    const rows = await Loan.aggregate([
      { $match: { ownerId: new mongoose.Types.ObjectId(String(ownerId)) } },
      { $group: { _id: '$status', count: { $sum: 1 } } },
    ]);
    const counts = Object.fromEntries(Object.values(LOAN_STATUS).map((s) => [s, 0]));
    for (const r of rows) counts[r._id] = r.count;
    return counts;
  },

  /** How many loans (any status) each borrower has: Map borrowerId -> count. */
  async countForBorrowers(ownerId, borrowerIds) {
    const rows = await Loan.aggregate([
      {
        $match: {
          ownerId: new mongoose.Types.ObjectId(String(ownerId)),
          borrowerId: { $in: borrowerIds.map((id) => new mongoose.Types.ObjectId(String(id))) },
        },
      },
      { $group: { _id: '$borrowerId', count: { $sum: 1 } } },
    ]);
    return new Map(rows.map((r) => [r._id.toString(), r.count]));
  },

  /** Active loans of these borrowers (for the borrower list's loan count / outstanding). */
  activeForBorrowers(ownerId, borrowerIds) {
    return Loan.find({
      ownerId,
      borrowerId: { $in: borrowerIds.map((id) => new mongoose.Types.ObjectId(String(id))) },
      status: LOAN_STATUS.ACTIVE,
    })
      .select(
        'kind borrowerId startDate principalPaise principalOutstandingPaise interestUnpaidPaise interestAccruedTill interestPaidTotalPaise principalHistory rateBps ratePeriod interestType installments pendingChargesPaise penaltyPaise penaltyGraceDays interestPaidLog byajPenaltyExtraPaise byajPenaltyPaidPaise byajPenaltyWaivedPaise',
      )
      .lean();
  },
};

module.exports = loanRepository;
