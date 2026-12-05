/**
 * Collecting money on a loan (step 4). Every payment:
 *  - is split by the engine (charges → oldest kisht: penalty → interest → principal; byaj loans:
 *    charges → penalty → byaj → principal), never more than what is due;
 *  - updates the loan and writes a ledger entry in ONE database transaction, so two phones
 *    paying at the same moment can never lose or double-count money;
 *  - can be undone only if it is the latest payment of the loan and less than 7 days old.
 */
const mongoose = require('mongoose');
const ApiError = require('../../utils/ApiError');
const Loan = require('../loans/loan.model');
const Transaction = require('../transactions/transaction.model');
const loanRepository = require('../loans/loan.repository');
const loanService = require('../loans/loan.service');
const {
  effectiveKishte,
  kishtPenaltyLeftPaise,
  toStoredKishte,
  byajTerms,
  byajPenalty,
} = require('../loans/loan.penalty');
const { todayInIndia } = require('../loans/loan.validation');
const { LOAN_STATUS } = require('../../constants/loan_status');
const {
  LOAN_KIND,
  allocateSchedulePayment,
  applyToInstallments,
  allocateByajPayment,
  byajAccruedPaise,
  allocateDiscount,
  applyDiscount,
  scheduleDuePaise,
  interestLeftPaise,
} = require('../loans/engine');

const { TRANSACTION_TYPE } = Transaction;
const UNDO_DAYS = 7;
const MS_PER_DAY = 24 * 60 * 60 * 1000;

const rupeesToPaise = (r) => Math.round(r * 100);
const paiseToRupees = (p) => p / 100;
const parseDate = (ymd) => new Date(`${ymd}T00:00:00Z`);
const formatDate = (d) => d.toISOString().slice(0, 10);
const kindOf = (loan) => loan.kind ?? LOAN_KIND.BYAJ;

// ---------------------------------------------------------------------------
// Working out a payment (no writes)
// ---------------------------------------------------------------------------

/** Refuses payments the loan cannot take; returns nothing when all is fine. */
/** 409 for a loan that no longer takes money or changes. */
function notActive(loan) {
  return loan.status === LOAN_STATUS.CANCELLED
    ? ApiError.conflict('This loan was cancelled.', { code: 'LOAN_CANCELLED' })
    : ApiError.conflict('This loan is already closed.', { code: 'LOAN_CLOSED' });
}

function checkPayable(loan, dateYmd) {
  if (loan.status !== LOAN_STATUS.ACTIVE) throw notActive(loan);
  if (dateYmd < formatDate(loan.startDate)) {
    throw ApiError.badRequest('Payment date cannot be before the loan date');
  }
  if (loan.lastPaymentOn && dateYmd < formatDate(loan.lastPaymentOn)) {
    throw ApiError.badRequest(
      `Payment date cannot be before the last payment (${formatDate(loan.lastPaymentOn)})`,
    );
  }
}

/**
 * The split of `amountPaise` paid on `dateYmd`, and the loan fields after it.
 * Returns { allocation, update, before }.
 */
function planPayment(loan, amountPaise, dateYmd) {
  checkPayable(loan, dateYmd);
  const date = parseDate(dateYmd);
  const before = {
    status: loan.status,
    closedAt: loan.closedAt ?? null,
    lastPaymentOn: loan.lastPaymentOn ?? null,
    pendingChargesPaise: loan.pendingChargesPaise ?? 0,
    principalOutstandingPaise: loan.principalOutstandingPaise,
  };

  if (kindOf(loan) === LOAN_KIND.BYAJ) {
    const terms = byajTerms(loan);
    const paidBefore = loan.interestPaidTotalPaise ?? 0;
    const interestDuePaise = Math.max(
      0,
      byajAccruedPaise(terms, dateYmd) - paidBefore - (loan.byajInterestWaivedPaise ?? 0),
    );
    const penalty = byajPenalty(loan, dateYmd);
    const allocation = allocateByajPayment(
      {
        principalOutstandingPaise: loan.principalOutstandingPaise,
        interestDuePaise,
        penaltyDuePaise: penalty.duePaise,
        pendingChargesPaise: loan.pendingChargesPaise ?? 0,
      },
      amountPaise,
    );
    const paidLog = [...(loan.interestPaidLog ?? [])];
    if (allocation.interestPaise > 0) {
      paidLog.push({ on: date, totalPaise: paidBefore + allocation.interestPaise });
    }
    const outstanding = loan.principalOutstandingPaise - allocation.principalPaise;
    const history = [...(loan.principalHistory ?? [])];
    if (allocation.principalPaise > 0) history.push({ on: date, outstandingPaise: outstanding });
    Object.assign(before, {
      interestPaidTotalPaise: paidBefore,
      interestUnpaidPaise: loan.interestUnpaidPaise ?? 0,
      interestAccruedTill: loan.interestAccruedTill,
      principalHistory: loan.principalHistory ?? [],
      interestPaidLog: loan.interestPaidLog ?? [],
      byajPenaltyPaidPaise: loan.byajPenaltyPaidPaise ?? 0,
    });
    return {
      allocation,
      before,
      update: {
        principalOutstandingPaise: outstanding,
        interestPaidTotalPaise: paidBefore + allocation.interestPaise,
        // kept in step for older code: byaj owed up to the payment date
        interestUnpaidPaise: interestDuePaise - allocation.interestPaise,
        interestAccruedTill: date,
        principalHistory: history,
        interestPaidLog: paidLog,
        byajPenaltyPaidPaise: (loan.byajPenaltyPaidPaise ?? 0) + allocation.penaltyPaise,
        pendingChargesPaise: (loan.pendingChargesPaise ?? 0) - allocation.chargesPaise,
        lastPaymentOn: date,
        ...(allocation.closesLoan ? { status: LOAN_STATUS.CLOSED, closedAt: date } : {}),
      },
    };
  }

  // Penalties as they stand on the payment day (automatic + added by hand).
  const effective = effectiveKishte(loan, dateYmd);
  const allocation = allocateSchedulePayment(
    { installments: effective, pendingChargesPaise: loan.pendingChargesPaise ?? 0 },
    amountPaise,
  );
  const installments = toStoredKishte(applyToInstallments(effective, allocation.kishte), date);
  const principalPaid = installments.reduce((t, k) => t + (k.principalPaidPaise ?? 0), 0);
  return {
    allocation,
    before,
    update: {
      installments,
      principalOutstandingPaise: loan.principalPaise - principalPaid,
      pendingChargesPaise: (loan.pendingChargesPaise ?? 0) - allocation.chargesPaise,
      lastPaymentOn: date,
      ...(allocation.closesLoan ? { status: LOAN_STATUS.CLOSED, closedAt: date } : {}),
    },
  };
}

// ---------------------------------------------------------------------------
// Responses
// ---------------------------------------------------------------------------

function allocationView(a = {}) {
  return {
    discount: paiseToRupees(a.discountPaise ?? 0),
    charges: paiseToRupees(a.chargesPaise ?? 0),
    penalty: paiseToRupees(a.penaltyPaise ?? 0),
    interest: paiseToRupees(a.interestPaise ?? 0),
    principal: paiseToRupees(a.principalPaise ?? 0),
    kishte: (a.kishte ?? []).map((k) => ({
      no: k.no,
      penalty: paiseToRupees(k.penaltyPaise),
      interest: paiseToRupees(k.interestPaise),
      principal: paiseToRupees(k.principalPaise),
    })),
  };
}

function transactionView(t, { latestPaymentId } = {}) {
  const ageDays = (Date.now() - new Date(t.createdAt).getTime()) / MS_PER_DAY;
  return {
    id: t._id.toString(),
    type: t.type,
    date: formatDate(t.date),
    amount: paiseToRupees(t.amountPaise),
    mode: t.mode ?? null,
    note: t.note ?? null,
    allocation:
      t.type === TRANSACTION_TYPE.PAYMENT || t.type === TRANSACTION_TYPE.PAYMENT_REVERSAL
        ? allocationView(t.allocation)
        : null,
    reversed: Boolean(t.reversedAt),
    reason: t.reason ?? null,
    kishtNo: t.kishtNo ?? null,
    canUndo:
      t.type === TRANSACTION_TYPE.PAYMENT
      && !t.reversedAt
      && latestPaymentId === t._id.toString()
      && ageDays < UNDO_DAYS,
    createdAt: t.createdAt,
  };
}

const today = () => parseDate(todayInIndia());

// ---------------------------------------------------------------------------
// Use cases
// ---------------------------------------------------------------------------

async function findLoanOr404(ownerId, loanId, session) {
  const loan = await Loan.findOne({ _id: loanId, ownerId }).session(session ?? null).lean();
  if (!loan) throw ApiError.notFound('Loan not found');
  return loan;
}

/** What a payment would do: the split and what is left after. Nothing is saved. */
async function previewPayment(ownerId, loanId, { amount, date }) {
  const loan = await findLoanOr404(ownerId, loanId);
  const amountPaise = rupeesToPaise(amount);
  const { allocation, update } = planPayment(loan, amountPaise, date);
  const after = { ...loan, ...update };
  const response = loanService.toLoanResponse(after, today());
  return {
    amount,
    date,
    allocation: allocationView(allocation),
    closesLoan: allocation.closesLoan,
    dueBefore: paiseToRupees(allocation.duePaise),
    dueAfter: response.totalOutstanding,
  };
}

/**
 * Saves a payment. The same Idempotency-Key again returns the first payment
 * ({ replayed: true }) instead of taking the money twice.
 */
async function collectPayment(ownerId, loanId, input, { idempotencyKey } = {}) {
  return savePayment(ownerId, loanId, input, { idempotencyKey });
}

/**
 * Settle early (P7): let go `discount` of the interest still left and take everything else
 * now, in one go; the loan closes. Undo of this payment brings the discount back too.
 */
async function settleLoan(ownerId, loanId, input, { idempotencyKey } = {}) {
  return savePayment(ownerId, loanId, input, { idempotencyKey, settle: true });
}

/**
 * The loan with the settlement discount let go (not saved), the paise amount that closes it,
 * and the discount split.
 */
function planSettlement(loan, discountPaise, dateYmd) {
  checkPayable(loan, dateYmd);
  if (kindOf(loan) === LOAN_KIND.BYAJ) {
    const owed = Math.max(
      0,
      byajAccruedPaise(byajTerms(loan), dateYmd)
        - (loan.interestPaidTotalPaise ?? 0)
        - (loan.byajInterestWaivedPaise ?? 0),
    );
    if (discountPaise > owed) {
      throw ApiError.badRequest(
        `The discount can be at most the byaj still left (₹${(owed / 100).toFixed(2)}).`,
      );
    }
    const discounted = { ...loan, byajInterestWaivedPaise: (loan.byajInterestWaivedPaise ?? 0) + discountPaise };
    const amountPaise = owed - discountPaise
      + byajPenalty(discounted, dateYmd).duePaise
      + loan.principalOutstandingPaise
      + (loan.pendingChargesPaise ?? 0);
    return { discounted, amountPaise, discountKishte: undefined };
  }
  const effective = effectiveKishte(loan, dateYmd);
  const discountKishte = allocateDiscount(effective, discountPaise);
  const discounted = { ...loan, installments: applyDiscount(loan.installments, discountKishte) };
  const amountPaise = scheduleDuePaise({
    installments: effectiveKishte(discounted, dateYmd),
    pendingChargesPaise: loan.pendingChargesPaise ?? 0,
  });
  return { discounted, amountPaise, discountKishte };
}

async function savePayment(ownerId, loanId, input, { idempotencyKey, settle = false } = {}) {
  if (idempotencyKey) {
    const existing = await Transaction.findOne({ ownerId, idempotencyKey }).lean();
    if (existing) return replay(ownerId, existing);
  }

  const session = await mongoose.startSession();
  let saved;
  try {
    await session.withTransaction(async () => {
      // Read inside the transaction: a payment saved meanwhile by another phone makes this
      // one retry on fresh numbers instead of overwriting it.
      const loan = await findLoanOr404(ownerId, loanId, session);
      let toPay = loan;
      let amountPaise = rupeesToPaise(input.amount ?? 0);
      let discountPaise = 0;
      let discountKishte;
      if (settle) {
        discountPaise = rupeesToPaise(input.discount ?? 0);
        const plan = planSettlement(loan, discountPaise, input.date);
        toPay = plan.discounted;
        amountPaise = plan.amountPaise;
        discountKishte = plan.discountKishte;
      }
      const { allocation, update, before } = planPayment(toPay, amountPaise, input.date);
      if (settle) {
        if (!allocation.closesLoan) throw new Error('Settlement did not close the loan');
        // Undo must restore the loan as it was before the discount too.
        before.byajInterestWaivedPaise = loan.byajInterestWaivedPaise ?? 0;
        if (kindOf(loan) === LOAN_KIND.BYAJ) update.byajInterestWaivedPaise = toPay.byajInterestWaivedPaise;
        allocation.discountPaise = discountPaise;
        allocation.discountKishte = discountKishte;
      }

      const res = await Loan.updateOne(
        { _id: loan._id, ownerId, updatedAt: loan.updatedAt },
        { $set: update },
        { session },
      );
      if (res.matchedCount !== 1) {
        const err = new Error('Loan changed while saving');
        err.errorLabels = ['TransientTransactionError']; // withTransaction retries
        throw err;
      }
      const { duePaise, closesLoan, ...stored } = allocation;
      [saved] = await Transaction.create(
        [
          {
            ownerId,
            loanId: loan._id,
            borrowerId: loan.borrowerId,
            type: TRANSACTION_TYPE.PAYMENT,
            date: parseDate(input.date),
            amountPaise,
            mode: input.mode,
            note: input.note,
            allocation: stored,
            before,
            idempotencyKey,
          },
        ],
        { session },
      );
    });
  } catch (err) {
    if (idempotencyKey && err && err.code === 11000 && err.keyPattern?.idempotencyKey) {
      const existing = await Transaction.findOne({ ownerId, idempotencyKey }).lean();
      return replay(ownerId, existing);
    }
    throw err;
  } finally {
    await session.endSession();
  }

  const loan = await loanRepository.findOne(ownerId, loanId);
  return {
    payment: transactionView(saved.toObject(), { latestPaymentId: saved._id.toString() }),
    loan: loanService.toLoanResponse(loan, today()),
    replayed: false,
  };
}

async function replay(ownerId, existing) {
  const loan = await loanRepository.findOne(ownerId, existing.loanId);
  return {
    payment: transactionView(existing),
    loan: loanService.toLoanResponse(loan, today()),
    replayed: true,
  };
}

/** Latest payment of a loan that is not undone (only it may be undone). */
function latestPayment(ownerId, loanId, session) {
  return Transaction.findOne({
    ownerId,
    loanId,
    type: TRANSACTION_TYPE.PAYMENT,
    reversedAt: null,
  })
    .sort({ date: -1, _id: -1 })
    .session(session ?? null)
    .lean();
}

/** Undo a wrong payment: puts the loan back exactly as it was before it. */
async function undoPayment(ownerId, loanId, paymentId, { reason }) {
  const session = await mongoose.startSession();
  try {
    await session.withTransaction(async () => {
      const loan = await findLoanOr404(ownerId, loanId, session);
      const payment = await Transaction.findOne({
        _id: paymentId,
        ownerId,
        loanId: loan._id,
        type: TRANSACTION_TYPE.PAYMENT,
      }).session(session).lean();
      if (!payment) throw ApiError.notFound('Payment not found');
      if (payment.reversedAt) {
        throw ApiError.conflict('This payment was already undone.', { code: 'PAYMENT_ALREADY_UNDONE' });
      }
      const latest = await latestPayment(ownerId, loan._id, session);
      if (!latest || latest._id.toString() !== payment._id.toString()) {
        throw ApiError.conflict('Only the latest payment of a loan can be undone.', {
          code: 'NOT_LATEST_PAYMENT',
        });
      }
      if (Date.now() - new Date(payment.createdAt).getTime() >= UNDO_DAYS * MS_PER_DAY) {
        throw ApiError.conflict(`A payment can be undone only within ${UNDO_DAYS} days.`, {
          code: 'UNDO_TOO_LATE',
        });
      }

      const b = payment.before ?? {};
      const set = {
        status: b.status ?? LOAN_STATUS.ACTIVE,
        closedAt: b.closedAt ?? null,
        lastPaymentOn: b.lastPaymentOn ?? null,
        pendingChargesPaise: b.pendingChargesPaise ?? 0,
        principalOutstandingPaise: b.principalOutstandingPaise,
      };
      if (kindOf(loan) === LOAN_KIND.BYAJ) {
        Object.assign(set, {
          interestPaidTotalPaise: b.interestPaidTotalPaise ?? 0,
          interestUnpaidPaise: b.interestUnpaidPaise ?? 0,
          interestAccruedTill: b.interestAccruedTill ?? loan.startDate,
          principalHistory: b.principalHistory ?? [],
          interestPaidLog: b.interestPaidLog ?? [],
          byajPenaltyPaidPaise: b.byajPenaltyPaidPaise ?? 0,
          byajInterestWaivedPaise: b.byajInterestWaivedPaise ?? 0,
        });
      } else {
        // Kishte this payment had cleared are no longer cleared (their penalty may come back).
        set.installments = toStoredKishte(
          applyDiscount(
            applyToInstallments(loan.installments, payment.allocation.kishte ?? [], -1),
            payment.allocation.discountKishte ?? [],
            -1,
          ),
          null,
        );
      }

      const res = await Loan.updateOne(
        { _id: loan._id, ownerId, updatedAt: loan.updatedAt },
        { $set: set },
        { session },
      );
      if (res.matchedCount !== 1) {
        const err = new Error('Loan changed while saving');
        err.errorLabels = ['TransientTransactionError'];
        throw err;
      }
      const now = new Date();
      await Transaction.updateOne(
        { _id: payment._id },
        { $set: { reversedAt: now, reason } },
        { session },
      );
      await Transaction.create(
        [
          {
            ownerId,
            loanId: loan._id,
            borrowerId: loan.borrowerId,
            type: TRANSACTION_TYPE.PAYMENT_REVERSAL,
            date: parseDate(todayInIndia()),
            amountPaise: payment.amountPaise,
            mode: payment.mode,
            reversesId: payment._id,
            reason,
          },
        ],
        { session },
      );
    });
  } finally {
    await session.endSession();
  }
  const loan = await loanRepository.findOne(ownerId, loanId);
  return { loan: loanService.toLoanResponse(loan, today()) };
}

/**
 * The lender adds penalty (on top of the automatic one) or waives some/all of it, with a reason.
 * EMI / one-time loans: per kisht (kishtNo). Byaj loans: for the loan.
 */
async function adjustPenalty(ownerId, loanId, { action, amount, kishtNo, reason }) {
  const amountPaise = rupeesToPaise(amount);
  const session = await mongoose.startSession();
  try {
    await session.withTransaction(async () => {
      const loan = await findLoanOr404(ownerId, loanId, session);
      if (loan.status !== LOAN_STATUS.ACTIVE) throw notActive(loan);
      const todayYmd = todayInIndia();
      const set = {};

      if (kindOf(loan) === LOAN_KIND.BYAJ) {
        if (action === 'waive') {
          const due = byajPenalty(loan, todayYmd).duePaise;
          if (amountPaise > due) throw tooMuchWaive(due);
          set.byajPenaltyWaivedPaise = (loan.byajPenaltyWaivedPaise ?? 0) + amountPaise;
        } else {
          set.byajPenaltyExtraPaise = (loan.byajPenaltyExtraPaise ?? 0) + amountPaise;
        }
      } else {
        if (!kishtNo) throw ApiError.badRequest('Choose the kisht');
        const index = (loan.installments ?? []).findIndex((k) => k.no === kishtNo);
        if (index < 0) throw ApiError.notFound('Kisht not found');
        const installments = loan.installments.map((k) => ({ ...k }));
        if (action === 'waive') {
          const due = kishtPenaltyLeftPaise(effectiveKishte(loan, todayYmd)[index]);
          if (amountPaise > due) throw tooMuchWaive(due);
          installments[index].penaltyWaivedPaise = (installments[index].penaltyWaivedPaise ?? 0) + amountPaise;
        } else {
          installments[index].penaltyPaise = (installments[index].penaltyPaise ?? 0) + amountPaise;
        }
        set.installments = installments;
      }

      const res = await Loan.updateOne(
        { _id: loan._id, ownerId, updatedAt: loan.updatedAt },
        { $set: set },
        { session },
      );
      if (res.matchedCount !== 1) {
        const err = new Error('Loan changed while saving');
        err.errorLabels = ['TransientTransactionError'];
        throw err;
      }
      await Transaction.create(
        [
          {
            ownerId,
            loanId: loan._id,
            borrowerId: loan.borrowerId,
            type: action === 'waive' ? TRANSACTION_TYPE.PENALTY_WAIVED : TRANSACTION_TYPE.PENALTY_ADDED,
            date: parseDate(todayYmd),
            amountPaise,
            kishtNo: kindOf(loan) === LOAN_KIND.BYAJ ? undefined : kishtNo,
            reason,
          },
        ],
        { session },
      );
    });
  } finally {
    await session.endSession();
  }
  const loan = await loanRepository.findOne(ownerId, loanId);
  return { loan: loanService.toLoanResponse(loan, today()) };
}

const tooMuchWaive = (duePaise) =>
  ApiError.badRequest(
    duePaise > 0
      ? `Only ₹${(duePaise / 100).toFixed(2)} penalty is left to waive.`
      : 'There is no penalty to waive.',
  );

/** What closing the loan today would take, and the most interest that can be let go. */
async function settlementQuote(ownerId, loanId, { date }) {
  const loan = await findLoanOr404(ownerId, loanId);
  checkPayable(loan, date);
  let parts;
  if (kindOf(loan) === LOAN_KIND.BYAJ) {
    parts = {
      chargesPaise: loan.pendingChargesPaise ?? 0,
      penaltyPaise: byajPenalty(loan, date).duePaise,
      interestPaise: Math.max(
        0,
        byajAccruedPaise(byajTerms(loan), date)
          - (loan.interestPaidTotalPaise ?? 0)
          - (loan.byajInterestWaivedPaise ?? 0),
      ),
      principalPaise: loan.principalOutstandingPaise,
    };
  } else {
    const effective = effectiveKishte(loan, date);
    parts = {
      chargesPaise: loan.pendingChargesPaise ?? 0,
      penaltyPaise: effective.reduce((t, k) => t + kishtPenaltyLeftPaise(k), 0),
      interestPaise: interestLeftPaise(effective),
      principalPaise: effective.reduce((t, k) => t + k.principalPaise - (k.principalPaidPaise ?? 0), 0),
    };
  }
  const totalPaise = parts.chargesPaise + parts.penaltyPaise + parts.interestPaise + parts.principalPaise;
  return {
    date,
    charges: paiseToRupees(parts.chargesPaise),
    penalty: paiseToRupees(parts.penaltyPaise),
    interest: paiseToRupees(parts.interestPaise),
    principal: paiseToRupees(parts.principalPaise),
    total: paiseToRupees(totalPaise),
    maxDiscount: paiseToRupees(parts.interestPaise),
  };
}

/**
 * Cancel a loan entered by mistake (P8: never edited or deleted). Only while it has no payment
 * (undone ones do not count). It stays in history as cancelled and is left out of every total.
 */
async function cancelLoan(ownerId, loanId, { reason }) {
  const session = await mongoose.startSession();
  try {
    await session.withTransaction(async () => {
      const loan = await findLoanOr404(ownerId, loanId, session);
      if (loan.status !== LOAN_STATUS.ACTIVE) throw notActive(loan);
      const paid = await Transaction.exists({
        ownerId,
        loanId: loan._id,
        type: TRANSACTION_TYPE.PAYMENT,
        reversedAt: null,
      }).session(session);
      if (paid) {
        throw ApiError.conflict(
          'This loan already has payments, so it cannot be cancelled. Undo them first, or settle it.',
          { code: 'LOAN_HAS_PAYMENTS' },
        );
      }
      const now = new Date();
      const res = await Loan.updateOne(
        { _id: loan._id, ownerId, updatedAt: loan.updatedAt },
        { $set: { status: LOAN_STATUS.CANCELLED, cancelledAt: now, cancelReason: reason } },
        { session },
      );
      if (res.matchedCount !== 1) {
        const err = new Error('Loan changed while saving');
        err.errorLabels = ['TransientTransactionError'];
        throw err;
      }
      await Transaction.create(
        [
          {
            ownerId,
            loanId: loan._id,
            borrowerId: loan.borrowerId,
            type: TRANSACTION_TYPE.LOAN_CANCELLED,
            date: parseDate(todayInIndia()),
            amountPaise: loan.payoutPaise ?? loan.principalPaise,
            reason,
          },
        ],
        { session },
      );
    });
  } finally {
    await session.endSession();
  }
  const loan = await loanRepository.findOne(ownerId, loanId);
  return { loan: loanService.toLoanResponse(loan, today()) };
}

/** The loan's ledger, newest first. */
async function listTransactions(ownerId, loanId) {
  const loan = await findLoanOr404(ownerId, loanId);
  const [items, latest] = await Promise.all([
    Transaction.find({ ownerId, loanId: loan._id }).sort({ date: -1, _id: -1 }).limit(500).lean(),
    latestPayment(ownerId, loan._id),
  ]);
  const latestPaymentId = latest?._id.toString();
  return { items: items.map((t) => transactionView(t, { latestPaymentId })) };
}

module.exports = {
  UNDO_DAYS,
  planPayment,
  previewPayment,
  collectPayment,
  undoPayment,
  listTransactions,
  adjustPenalty,
  settlementQuote,
  settleLoan,
  cancelLoan,
};
