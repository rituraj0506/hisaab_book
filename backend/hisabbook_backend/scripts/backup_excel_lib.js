/**
 * The sheets of the "records from a backup" Excel (owner, 25 Dec 2026): if the server or the
 * database is ever lost, the client gets every loan, payment and amount left in a readable
 * file. Reads the database the default mongoose connection points at (in backup_to_excel.js a
 * temporary one the backup was restored into). One workbook = one account (owner, 25 Dec 2026):
 * a test account's data never ends up in the client's file.
 *
 * Every amount comes from the app's own code, never worked out again here: a loan goes through
 * toLoanResponse (the loan screen and statements), a payment through transactionView, and
 * "received" through receivedTotals. "Left" and "late" are as of `asOf` (the backup's day).
 * Never written: password hashes, login sessions, internal ids, Aadhaar / PAN.
 */
const Loan = require('../src/modules/loans/loan.model');
const Borrower = require('../src/modules/borrowers/borrower.model');
const Transaction = require('../src/modules/transactions/transaction.model');
const User = require('../src/modules/users/user.model');
const { toLoanResponse } = require('../src/modules/loans/loan.service');
const { receivedTotals } = require('../src/modules/statements/statement.service');
const { transactionView } = require('../src/modules/payments/payment.service');
const { LOAN_STATUS } = require('../src/constants/loan_status');

const { TRANSACTION_TYPE } = Transaction;

const KIND = { emi: 'EMI', one_time: 'One-time', byaj: 'Monthly interest (byaj)' };
const STATUS = { active: 'Open', closed: 'Closed', cancelled: 'Cancelled' };
const PURPOSE = {
  e_rickshaw: 'E-rickshaw', battery: 'Battery', two_wheeler: 'Two-wheeler', self_finance: 'Self finance',
  business: 'Business', mobile: 'Mobile', other: 'Other',
};
const MODE = { cash: 'Cash', upi: 'UPI', bank: 'Bank', other: 'Other' };
const PAID_FOR = { kisht: 'EMI', penalty: 'Penalty', settle: 'Settle (close loan)' };
const EMI_STATUS = { paid: 'Paid', overdue: 'Late', due: 'Due today', upcoming: 'Upcoming', cancelled: 'Cancelled' };

/** Sum of rupee amounts, added in whole paise (no float drift). */
const sum = (values) => Math.round(values.reduce((t, v) => t + Math.round((v ?? 0) * 100), 0)) / 100;
const asDate = (ymd) => new Date(`${ymd}T00:00:00Z`);
const label = (map, v) => (v ? map[v] ?? v : '');

function fullAddress(a) {
  if (!a) return '';
  const parts = [a.line, a.landmark, a.city, a.district, a.state, a.pincode].map((v) => String(v ?? '').trim().replace(/\s+/g, ' '));
  return parts.filter(Boolean).join(', ');
}

const accountOf = (u) => (u ? [u.businessName || u.name, u.mobile].filter(Boolean).join(' · ') : '');

/** Everything the sheets need, read once. */
async function load(asOf, ownerId) {
  const mine = { ownerId };
  const day = asDate(asOf);
  const users = new Map((await User.find({ _id: ownerId }, { name: 1, mobile: 1, businessName: 1 }).lean()).map((u) => [String(u._id), u]));
  const borrowers = await Borrower.find(mine).sort({ ownerId: 1, name: 1, _id: 1 }).lean();
  const byBorrower = new Map(borrowers.map((b) => [String(b._id), b]));
  const txByLoan = new Map();
  for (const t of await Transaction.find(mine).sort({ date: 1, _id: 1 }).lean()) {
    const k = String(t.loanId);
    if (!txByLoan.has(k)) txByLoan.set(k, []);
    txByLoan.get(k).push(t);
  }
  const loans = (await Loan.find(mine).sort({ ownerId: 1, startDate: 1, _id: 1 }).lean()).map((loan) => {
    const rows = txByLoan.get(String(loan._id)) ?? [];
    return {
      loan,
      view: toLoanResponse(loan, day),
      received: receivedTotals(rows),
      borrower: byBorrower.get(String(loan.borrowerId)),
      account: accountOf(users.get(String(loan.ownerId))),
    };
  });
  return { users, borrowers, loans, txByLoan };
}

function loansSheet(data) {
  const columns = [
    ['Account', 'text'], ['Loan no.', 'text'], ['Borrower', 'text'], ['Mobile', 'text'], ['Type', 'text'],
    ['For', 'text'], ['Vehicle no.', 'text'], ['Assigned to', 'text'], ['Given on', 'date'],
    ['Loan amount', 'money'], ['Cash given', 'money'], ['Interest', 'money'], ['Received', 'money'],
    ['Principal left', 'money'], ['Interest left', 'money'], ['Penalty left', 'money'], ['Total left', 'money'],
    ['Late EMIs', 'int'], ['Late amount', 'money'], ['Days late', 'int'], ['Status', 'text'], ['Closed on', 'date'],
    ['Last payment', 'date'], ['Note', 'text'],
  ];
  const rows = data.loans.map(({ loan, view: v, received, borrower, account }) => [
    account, v.loanNumber, borrower?.name ?? '', borrower?.mobile ?? '', label(KIND, v.kind),
    v.purpose === 'other' && v.purposeOther ? v.purposeOther : label(PURPOSE, v.purpose),
    v.asset?.vehicleNumber ?? '', v.assignedTo ?? 'Self', v.givenOn,
    v.principal, v.payout, v.interestSummary?.total ?? 0, received.amount,
    v.principalOutstanding, v.interestSummary?.left ?? 0, v.penaltyLeft ?? 0, v.totalOutstanding,
    v.overdueCount ?? 0, v.overdueAmount ?? 0, v.daysOverdue ?? 0,
    loan.status === LOAN_STATUS.CANCELLED && v.cancelReason ? `Cancelled (${v.cancelReason})` : label(STATUS, v.status),
    v.closedAt, v.lastPaymentOn, v.note ?? '',
  ]);
  const counted = data.loans.filter((l) => l.loan.status !== LOAN_STATUS.CANCELLED);
  const money = (pick) => sum(counted.map(pick));
  const total = [
    'Total (cancelled loans left out)', `${counted.length} loans`, '', '', '', '', '', '', '',
    money((l) => l.view.principal), money((l) => l.view.payout), money((l) => l.view.interestSummary?.total),
    money((l) => l.received.amount), money((l) => l.view.principalOutstanding), money((l) => l.view.interestSummary?.left),
    money((l) => l.view.penaltyLeft), money((l) => l.view.totalOutstanding), counted.reduce((t, l) => t + (l.view.overdueCount ?? 0), 0),
    money((l) => l.view.overdueAmount), '', '', '', '', '',
  ];
  return { name: 'Loans', columns: columns.map(([header, type]) => ({ header, type })), rows, total };
}

function borrowersSheet(data) {
  const columns = [
    ['Account', 'text'], ['Name', 'text'], ['Mobile', 'text'], ['Address', 'text'], ['Loans', 'int'], ['Open loans', 'int'],
    ['Loan amount', 'money'], ['Received', 'money'], ['Total left', 'money'], ['Late amount', 'money'], ['Removed from app', 'text'],
  ];
  const loansOf = new Map();
  for (const l of data.loans) {
    if (l.loan.status === LOAN_STATUS.CANCELLED) continue;
    const k = String(l.loan.borrowerId);
    if (!loansOf.has(k)) loansOf.set(k, []);
    loansOf.get(k).push(l);
  }
  const rows = data.borrowers.map((b) => {
    const ls = loansOf.get(String(b._id)) ?? [];
    return [
      accountOf(data.users.get(String(b.ownerId))), b.name, b.mobile ?? '', fullAddress(b.address), ls.length,
      ls.filter((l) => l.loan.status === LOAN_STATUS.ACTIVE).length,
      sum(ls.map((l) => l.view.principal)), sum(ls.map((l) => l.received.amount)),
      sum(ls.map((l) => l.view.totalOutstanding)), sum(ls.map((l) => l.view.overdueAmount)),
      b.archivedAt ? 'Yes' : '',
    ];
  });
  const col = (i) => sum(rows.map((r) => r[i]));
  const total = [
    'Total', `${rows.length} borrowers`, '', '', rows.reduce((t, r) => t + r[4], 0), rows.reduce((t, r) => t + r[5], 0),
    col(6), col(7), col(8), col(9), '',
  ];
  return { name: 'Borrowers', columns: columns.map(([header, type]) => ({ header, type })), rows, total };
}

function paymentsSheet(data) {
  const columns = [
    ['Account', 'text'], ['Date', 'date'], ['Receipt no.', 'text'], ['Loan no.', 'text'], ['Borrower', 'text'],
    ['Mobile', 'text'], ['Amount', 'money'], ['Mode', 'text'], ['Paid for', 'text'], ['EMI no.', 'int'],
    ['To interest', 'money'], ['To principal', 'money'], ['To penalty', 'money'], ['To charges', 'money'],
    ['Discount given', 'money'], ['Undone', 'text'], ['Note', 'text'],
  ];
  const rows = [];
  for (const { loan, borrower, account } of data.loans) {
    for (const t of data.txByLoan.get(String(loan._id)) ?? []) {
      if (t.type !== TRANSACTION_TYPE.PAYMENT) continue;
      const p = transactionView(t);
      rows.push([
        account, p.date, p.receiptNo ?? '', loan.loanNumber, borrower?.name ?? '', borrower?.mobile ?? '', p.amount,
        label(MODE, p.mode), label(PAID_FOR, p.purpose), p.kishtNo ?? null, p.allocation.interest, p.allocation.principal,
        p.allocation.penalty, p.allocation.charges, p.allocation.discount,
        p.reversed ? `Yes${p.reason ? ` (${p.reason})` : ''}` : '', p.note ?? '',
      ]);
    }
  }
  rows.sort((a, b) => (a[1] < b[1] ? -1 : a[1] > b[1] ? 1 : 0));
  const kept = rows.filter((r) => !r[15]);
  const col = (i) => sum(kept.map((r) => r[i]));
  const total = [
    'Total (undone payments left out)', '', `${kept.length} payments`, '', '', '', col(6), '', '', null,
    col(10), col(11), col(12), col(13), col(14), '', '',
  ];
  return { name: 'Payments', columns: columns.map(([header, type]) => ({ header, type })), rows, total };
}

function emiSheet(data) {
  const columns = [
    ['Account', 'text'], ['Loan no.', 'text'], ['Borrower', 'text'], ['Mobile', 'text'], ['EMI no.', 'int'], ['Due on', 'date'],
    ['EMI amount', 'money'], ['Principal', 'money'], ['Interest', 'money'], ['Paid', 'money'], ['Left', 'money'],
    ['Penalty', 'money'], ['Penalty paid', 'money'], ['Penalty waived', 'money'], ['Penalty left', 'money'], ['Status', 'text'],
  ];
  const rows = [];
  for (const { view: v, borrower, account } of data.loans) {
    for (const k of v.installments ?? []) {
      rows.push([
        account, v.loanNumber, borrower?.name ?? '', borrower?.mobile ?? '', k.no, k.dueOn, k.total, k.principal, k.interest,
        k.paid, k.due, k.penalty, k.penaltyPaid, k.penaltyWaived, k.penaltyLeft, label(EMI_STATUS, k.status),
      ]);
    }
  }
  return { name: 'EMI schedule', columns: columns.map(([header, type]) => ({ header, type })), rows };
}

function summarySheet(data, sheets, { asOf, madeAt, backupName }) {
  const loans = sheets.find((s) => s.name === 'Loans').total;
  const payments = sheets.find((s) => s.name === 'Payments').total;
  const count = (status) => data.loans.filter((l) => l.loan.status === status).length;
  const rows = [
    ['Borrowers', data.borrowers.length, null],
    ['Loans (cancelled left out)', data.loans.length - count(LOAN_STATUS.CANCELLED), null],
    ['Open loans', count(LOAN_STATUS.ACTIVE), null],
    ['Closed loans', count(LOAN_STATUS.CLOSED), null],
    ['Cancelled loans', count(LOAN_STATUS.CANCELLED), null],
    ['Loan amount given', null, loans[9]],
    ['Cash given in hand', null, loans[10]],
    ['Payments received', Number.parseInt(payments[2], 10), payments[6]],
    ['Principal left', null, loans[13]],
    ['Interest left', null, loans[14]],
    ['Penalty left', null, loans[15]],
    ['Total left', null, loans[16]],
    ['Late (EMIs / amount)', loans[17], loans[18]],
  ];
  const fmt = (ymd) => ymd.split('-').reverse().join('-');
  return {
    name: 'Summary',
    title: [
      'AK Finance — records from a backup',
      `Account: ${[...data.users.values()].map(accountOf).join('; ')}`,
      `Backup made ${madeAt} (India time) · file ${backupName}`,
      `Amounts left and late are as of ${fmt(asOf)}, the day of the backup.`,
      'Sheets: Borrowers, Loans, Payments, EMI schedule. Cancelled loans and undone payments are not in the totals.',
    ],
    columns: [{ header: 'What', type: 'text' }, { header: 'Count', type: 'int' }, { header: 'Amount', type: 'money' }],
    rows,
  };
}

/** One account's workbook: Summary, Borrowers, Loans, Payments, EMI schedule. */
async function buildWorkbook({ ownerId, asOf, madeAt, backupName }) {
  if (!ownerId) throw new Error('ownerId is required: one workbook per account');
  const data = await load(asOf, ownerId);
  const sheets = [borrowersSheet(data), loansSheet(data), paymentsSheet(data), emiSheet(data)];
  return [summarySheet(data, sheets, { asOf, madeAt, backupName }), ...sheets];
}

/** Accounts that have anything to show (borrowers or loans), oldest first. */
async function accountsWithData() {
  const owners = new Set([...(await Borrower.distinct('ownerId')), ...(await Loan.distinct('ownerId'))].map(String));
  return (await User.find({}, { name: 1, mobile: 1, businessName: 1 }).sort({ _id: 1 }).lean())
    .filter((u) => owners.has(String(u._id)));
}

module.exports = { buildWorkbook, accountsWithData, fullAddress };
