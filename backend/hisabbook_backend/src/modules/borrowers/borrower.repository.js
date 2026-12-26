const mongoose = require('mongoose');
const Borrower = require('./borrower.model');

const escapeRegex = (text) => text.replace(/[.*+?^${}()|[\]\\]/g, '\\$&');

const LIVE = { archivedAt: null };
const DELETED = { archivedAt: { $ne: null } };

/** $push that keeps only the newest HISTORY_LIMIT entries. */
const pushHistory = (entry) => ({
  history: { $each: [entry], $slice: -Borrower.HISTORY_LIMIT },
});

// Every query here takes ownerId, so one lender can never reach another's borrowers.
const borrowerRepository = {
  create(ownerId, data) {
    return Borrower.create({ ...data, ownerId });
  },

  /** Ids of this owner's borrowers (deleted ones too) whose name or mobile contains `text`. */
  async idsMatching(ownerId, text) {
    const pattern = new RegExp(escapeRegex(text), 'i');
    const rows = await Borrower.find({ ownerId, $or: [{ name: pattern }, { mobile: pattern }] })
      .select('_id')
      .limit(500)
      .lean();
    return rows.map((r) => r._id);
  },

  /** A live (not deleted) borrower, with its history. */
  findOne(ownerId, borrowerId) {
    return Borrower.findOne({ _id: borrowerId, ownerId, ...LIVE }).lean();
  },

  findDeleted(ownerId, borrowerId) {
    return Borrower.findOne({ _id: borrowerId, ownerId, ...DELETED }).lean();
  },

  /**
   * A deleted borrower that looks like the same person:
   * Aadhaar or PAN first (certain), then mobile (likely).
   * Returns { borrower, matchedBy } or null.
   */
  async findDeletedMatch(ownerId, { aadhaar, pan, mobile }) {
    const checks = [
      ['aadhaar', aadhaar],
      ['pan', pan],
      ['mobile', mobile],
    ];
    for (const [field, value] of checks) {
      if (!value) continue;
      const borrower = await Borrower.findOne({ ownerId, [field]: value, ...DELETED })
        .sort({ archivedAt: -1 })
        .select('-history')
        .lean();
      if (borrower) return { borrower, matchedBy: field };
    }
    return null;
  },

  /** True when a borrower of this owner, live or deleted, has this value. */
  async isUsed(ownerId, field, value) {
    return Boolean(await Borrower.exists({ ownerId, [field]: value }));
  },

  /** Newest first. Returns limit + 1 rows so the caller knows if there is a next page. */
  /** `idsByNumber`: borrowers whose loans' vehicle / chassis number matches the search. */
  list(ownerId, { search, limit, cursor, status = 'active', idsByNumber = [] }) {
    const filter = { ownerId, ...(status === 'deleted' ? DELETED : LIVE) };
    if (cursor) filter._id = { $lt: cursor };
    if (search) {
      const pattern = new RegExp(escapeRegex(search), 'i');
      filter.$or = [{ name: pattern }, { mobile: pattern }, { 'address.city': pattern }, { _id: { $in: idsByNumber } }];
    }
    return Borrower.find(filter)
      .sort({ _id: -1 })
      .limit(limit + 1)
      .select('-history')
      .lean();
  },

  update(ownerId, borrowerId, { set, unset, history }) {
    return Borrower.findOneAndUpdate(
      { _id: borrowerId, ownerId, ...LIVE },
      buildUpdate({ set, unset, history }),
      { returnDocument: 'after', runValidators: true },
    ).lean();
  },

  /**
   * A loan was just made for this borrower: stamp it. False when the borrower is no
   * longer live (deleted at the same moment) — the caller then takes the loan back.
   */
  async stampLoan(ownerId, borrowerId) {
    const res = await Borrower.updateOne({ _id: borrowerId, ownerId, ...LIVE }, { $inc: { loanSeq: 1 } });
    return res.matchedCount === 1;
  },

  /** Live borrowers of this owner among `ids`: who collects from them now. */
  collectorsOf(ownerId, ids) {
    return Borrower.find({ _id: { $in: ids }, ownerId, ...LIVE }).select('collectorId').lean();
  },

  /** Gives the borrowers to `collectorId` (null = nobody); `items`: [{ id, history }]. */
  setCollector(ownerId, collectorId, items) {
    return Borrower.bulkWrite(
      items.map(({ id, history }) => ({
        updateOne: {
          filter: { _id: id, ownerId, ...LIVE },
          update: buildUpdate(
            collectorId
              ? { set: { collectorId }, history }
              : { unset: { collectorId: 1 }, history },
          ),
        },
      })),
      { ordered: false },
    );
  },

  /** How many live borrowers each employee has: Map employeeId -> count; 'none' = nobody's. */
  async countByCollector(ownerId) {
    const rows = await Borrower.aggregate([
      // aggregate() does not cast like find(): the owner id must be an ObjectId here.
      { $match: { ownerId: new mongoose.Types.ObjectId(String(ownerId)), ...LIVE } },
      { $group: { _id: { $ifNull: ['$collectorId', 'none'] }, count: { $sum: 1 } } },
    ]);
    return new Map(rows.map((r) => [String(r._id), r.count]));
  },

  /** Hide the borrower (has loan history). Only a live borrower can be archived. */
  archive(ownerId, borrowerId, loanSeq) {
    return Borrower.findOneAndUpdate(
      { _id: borrowerId, ownerId, ...LIVE, ...sameLoanSeq(loanSeq) },
      {
        $set: { archivedAt: new Date() },
        $push: pushHistory({ action: 'deleted', at: new Date() }),
      },
      { returnDocument: 'after' },
    ).lean();
  },

  /** Erase a borrower who never had a loan (added by mistake). */
  async hardDelete(ownerId, borrowerId, loanSeq) {
    const res = await Borrower.deleteOne({ _id: borrowerId, ownerId, ...LIVE, ...sameLoanSeq(loanSeq) });
    return res.deletedCount === 1;
  },

  /** Bring a deleted borrower back, applying any changed details at the same time. */
  restore(ownerId, borrowerId, { set, unset, history }) {
    return Borrower.findOneAndUpdate(
      { _id: borrowerId, ownerId, ...DELETED },
      buildUpdate({ set: { ...set, archivedAt: null }, unset, history }),
      { returnDocument: 'after', runValidators: true },
    ).lean();
  },
};

/** Filter: no loan was made since loanSeq was read (undefined = never stamped). */
function sameLoanSeq(loanSeq) {
  return { loanSeq: loanSeq == null ? { $exists: false } : loanSeq };
}

function buildUpdate({ set, unset, history }) {
  const update = {};
  if (set && Object.keys(set).length) update.$set = set;
  if (unset && Object.keys(unset).length) update.$unset = unset;
  if (history) update.$push = pushHistory(history);
  return update;
}

module.exports = borrowerRepository;
