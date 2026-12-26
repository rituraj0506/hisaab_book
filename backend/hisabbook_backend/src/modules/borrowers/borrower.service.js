const ApiError = require('../../utils/ApiError');
const borrowerRepository = require('./borrower.repository');
const loanRepository = require('../loans/loan.repository');
const loanService = require('../loans/loan.service');
const userRepository = require('../users/user.repository');

const ADDRESS_FIELDS = ['line', 'landmark', 'city', 'district', 'state', 'pincode'];
const KYC_FIELDS = new Set(['aadhaar', 'pan']);

/** Aadhaar / PAN in history and error details: last 4 characters only. */
function mask(field, value) {
  if (value == null) return null;
  const text = String(value);
  return KYC_FIELDS.has(field) ? `XXXX${text.slice(-4)}` : text;
}

const rupees = (n) => `₹${Number(n).toLocaleString('en-IN', { maximumFractionDigits: 2 })}`;

function toBorrowerResponse(borrower, summary, { withHistory = false, collectors } = {}) {
  const out = {
    id: borrower._id.toString(),
    name: borrower.name,
    mobile: borrower.mobile,
    aadhaar: borrower.aadhaar ?? null,
    pan: borrower.pan ?? null,
    address: borrower.address ?? null,
    notes: borrower.notes ?? null,
    loans: summary ?? { activeCount: 0, totalOutstanding: 0 },
    // The employee who collects from them: { id, name, active } or null.
    collector: collectors?.get(String(borrower.collectorId)) ?? null,
    // The employee who added them (same shape); null = the lender.
    addedBy: collectors?.get(String(borrower.addedBy)) ?? null,
    deletedAt: borrower.archivedAt ?? null,
    createdAt: borrower.createdAt,
    updatedAt: borrower.updatedAt,
  };
  if (withHistory) {
    // Newest first for the app.
    out.history = [...(borrower.history ?? [])].reverse().map((h) => ({
      at: h.at,
      action: h.action,
      changes: h.changes ?? [],
    }));
  }
  return out;
}

/**
 * Compares the current borrower with the requested changes.
 * Returns { set, unset, changes } with only the fields that really change.
 */
function diff(current, requested) {
  const set = {};
  const unset = {};
  const changes = [];

  for (const [field, value] of Object.entries(requested)) {
    if (value === undefined) continue;

    if (field === 'address') {
      const before = current.address ?? {};
      const after = value ?? {};
      const fieldChanges = ADDRESS_FIELDS.filter((k) => (before[k] ?? null) !== (after[k] ?? null)).map(
        (k) => ({ field: `address.${k}`, from: before[k] ?? null, to: after[k] ?? null }),
      );
      if (!fieldChanges.length) continue;
      changes.push(...fieldChanges);
      const hasAny = ADDRESS_FIELDS.some((k) => after[k] != null);
      if (hasAny) set.address = after;
      else unset.address = 1;
      continue;
    }

    const before = current[field] ?? null;
    if (before === value) continue;
    if (value === null) {
      if (before === null) continue;
      unset[field] = 1;
    } else {
      set[field] = value;
    }
    changes.push({ field, from: mask(field, before), to: mask(field, value) });
  }

  return { set, unset, changes };
}

/** One borrower for the profile screen: loan summary, total loans ever, history. */
async function withSummary(ownerId, borrower, options) {
  const key = borrower._id.toString();
  const [summaries, counts, collectors] = await Promise.all([
    loanService.summarizeByBorrower(ownerId, [borrower._id]),
    loanRepository.countForBorrowers(ownerId, [borrower._id]),
    userRepository.employeeNames(ownerId),
  ]);
  return {
    ...toBorrowerResponse(borrower, summaries.get(key), { ...options, collectors }),
    pastLoans: counts.get(key) ?? 0,
  };
}

/** Short card for "this person was deleted" prompts. */
async function deletedSummary(ownerId, borrower) {
  const counts = await loanRepository.countForBorrowers(ownerId, [borrower._id]);
  return {
    id: borrower._id.toString(),
    name: borrower.name,
    mobile: borrower.mobile,
    aadhaar: mask('aadhaar', borrower.aadhaar),
    deletedAt: borrower.archivedAt,
    pastLoans: counts.get(borrower._id.toString()) ?? 0,
  };
}

async function createBorrower(ownerId, { confirmNew, ...data }) {
  // Same person coming back after being deleted? Offer Restore instead of a duplicate.
  const match = await borrowerRepository.findDeletedMatch(ownerId, {
    aadhaar: data.aadhaar,
    pan: data.pan,
    mobile: confirmNew ? undefined : data.mobile,
  });
  if (match) {
    const certain = match.matchedBy !== 'mobile';
    throw ApiError.conflict(
      certain
        ? `${match.borrower.name} with this ${match.matchedBy === 'pan' ? 'PAN' : 'Aadhaar'} was deleted earlier. Restore them instead.`
        : `${match.borrower.name} with this mobile number was deleted earlier.`,
      {
        code: 'BORROWER_DELETED',
        data: {
          matchedBy: match.matchedBy,
          // A mobile match may be a different person; Aadhaar / PAN cannot be.
          canAddAsNew: !certain,
          borrower: await deletedSummary(ownerId, match.borrower),
        },
      },
    );
  }

  const borrower = await borrowerRepository.create(ownerId, data);
  return toBorrowerResponse(borrower.toObject(), undefined, { withHistory: true });
}

async function getBorrower(ownerId, borrowerId) {
  const borrower = await borrowerRepository.findOne(ownerId, borrowerId);
  if (!borrower) throw ApiError.notFound('Borrower not found');
  return withSummary(ownerId, borrower, { withHistory: true });
}

async function listBorrowers(ownerId, query) {
  const idsByNumber = query.search ? await loanRepository.borrowerIdsByNumber(ownerId, query.search) : [];
  const rows = await borrowerRepository.list(ownerId, { ...query, idsByNumber });
  const hasMore = rows.length > query.limit;
  const page = hasMore ? rows.slice(0, query.limit) : rows;
  const ids = page.map((b) => b._id);

  let items;
  if (query.status === 'deleted') {
    const counts = await loanRepository.countForBorrowers(ownerId, ids);
    items = page.map((b) => ({
      ...toBorrowerResponse(b),
      pastLoans: counts.get(b._id.toString()) ?? 0,
    }));
  } else {
    const [summaries, numbers, collectors] = await Promise.all([
      loanService.summarizeByBorrower(ownerId, ids),
      loanRepository.numbersForBorrowers(ownerId, ids),
      userRepository.employeeNames(ownerId),
    ]);
    items = page.map((b) => ({
      ...toBorrowerResponse(b, summaries.get(b._id.toString()), { collectors }),
      // Vehicle / chassis numbers of their loans, so the app can search the list by them.
      vehicleNumbers: numbers.get(b._id.toString()) ?? [],
    }));
  }

  return { items, nextCursor: hasMore ? page[page.length - 1]._id.toString() : null };
}

async function updateBorrower(ownerId, borrowerId, requested) {
  const current = await borrowerRepository.findOne(ownerId, borrowerId);
  if (!current) throw ApiError.notFound('Borrower not found');

  const { set, unset, changes } = diff(current, requested);
  if (!changes.length) return withSummary(ownerId, current, { withHistory: true });

  const borrower = await borrowerRepository.update(ownerId, borrowerId, {
    set,
    unset,
    history: { action: 'updated', at: new Date(), changes },
  });
  if (!borrower) throw ApiError.notFound('Borrower not found');
  return withSummary(ownerId, borrower, { withHistory: true });
}

/**
 * Delete rules:
 *  - active loans  -> 409, settle them first
 *  - never had a loan -> erased (added by mistake; Aadhaar/PAN become free)
 *  - only closed loans -> archived (hidden; history kept; can be restored)
 */
async function deleteBorrower(ownerId, borrowerId) {
  const borrower = await borrowerRepository.findOne(ownerId, borrowerId);
  if (!borrower) throw ApiError.notFound('Borrower not found');

  const summary = (await loanService.summarizeByBorrower(ownerId, [borrower._id])).get(
    borrower._id.toString(),
  );
  if (summary && summary.activeCount > 0) {
    const loans = summary.activeCount === 1 ? '1 active loan' : `${summary.activeCount} active loans`;
    throw ApiError.conflict(
      `${borrower.name} has ${loans} (${rupees(summary.totalOutstanding)} due). Settle them before deleting.`,
      { code: 'BORROWER_HAS_ACTIVE_LOANS', data: summary },
    );
  }

  const counts = await loanRepository.countForBorrowers(ownerId, [borrower._id]);
  const pastLoans = counts.get(borrower._id.toString()) ?? 0;

  // Delete only if no loan was made since the check above (BUG-5).
  const seq = borrower.loanSeq;
  const done =
    pastLoans === 0
      ? await borrowerRepository.hardDelete(ownerId, borrowerId, seq)
      : await borrowerRepository.archive(ownerId, borrowerId, seq);
  if (!done) {
    if (await borrowerRepository.findOne(ownerId, borrowerId)) {
      throw ApiError.conflict(`A loan was just added for ${borrower.name}. Check and try again.`, {
        code: 'BORROWER_CHANGED',
      });
    }
    throw ApiError.notFound('Borrower not found');
  }
  return { result: pastLoans === 0 ? 'deleted' : 'archived', pastLoans };
}

async function restoreBorrower(ownerId, borrowerId, requested = {}) {
  const current = await borrowerRepository.findDeleted(ownerId, borrowerId);
  if (!current) throw ApiError.notFound('Deleted borrower not found');

  const { set, unset, changes } = diff(current, requested);
  const borrower = await borrowerRepository.restore(ownerId, borrowerId, {
    set,
    unset,
    history: { action: 'restored', at: new Date(), changes },
  });
  if (!borrower) throw ApiError.notFound('Deleted borrower not found');
  return withSummary(ownerId, borrower, { withHistory: true });
}

/** Throws 404 unless the borrower exists and belongs to this owner. */
async function assertOwned(ownerId, borrowerId) {
  const borrower = await borrowerRepository.findOne(ownerId, borrowerId);
  if (!borrower) throw ApiError.notFound('Borrower not found');
  return borrower;
}

module.exports = {
  createBorrower,
  getBorrower,
  listBorrowers,
  updateBorrower,
  deleteBorrower,
  restoreBorrower,
  assertOwned,
};
