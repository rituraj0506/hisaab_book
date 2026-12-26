# HisabBook backend

REST API for HisabBook, a byaj (interest) loan ledger for lenders.
Node.js + Express + MongoDB (Mongoose). Built so far: **auth**, **borrowers**, **loans**, **payments** (collect, undo, penalty, settle, cancel, ledger), **collections**, **dashboard**, **reports** (kamai, PAR, statement rows for PDFs).
PDFs are made in the app from these reports.

## Setup

```bash
npm install
cp .env.example .env      # then fill MONGODB_URI and the two JWT secrets
npm run dev               # http://localhost:5000
npm test                  # in-memory MongoDB, never touches Atlas
```

Generate a JWT secret: `node -e "console.log(require('crypto').randomBytes(48).toString('hex'))"`.
The server refuses to start if a setting is missing or invalid.

## Conventions

- Base URL: `http://localhost:5000/api/v1`. Health: `GET /health`.
- Protected routes need `Authorization: Bearer <accessToken>`.
- Success: `{ "success": true, "message": "...", "data": { ... } }`
- Error: `{ "success": false, "message": "...", "errors": [{ "field": "body.mobile", "message": "..." }] }`
- JSON fields are camelCase. Money is sent in rupees (`50000`, `10000.5`) and stored as integer paise.
- Dates are `YYYY-MM-DD`. "Today" means today in India (Asia/Kolkata).
- Lists are newest first: `?limit=20` (max 50) and `?cursor=<nextCursor from the previous page>`.
- Every borrower and loan belongs to the logged-in owner. Another owner's id returns **404**.

## Endpoints

### Auth
| Method | Path | Body | Notes |
|---|---|---|---|
| POST | `/auth/register` | `name, mobile, password, businessName?` | 201 + `user, accessToken, refreshToken` |
| POST | `/auth/login` | `mobile, password` | access token 15 min, refresh token 30 days |
| POST | `/auth/refresh` | `refreshToken` | new pair; each refresh token works once |
| POST | `/auth/logout` | `refreshToken` | ends this device's session |
| GET | `/auth/me` | | current user |
| GET / PATCH | `/users/me` | `name?, businessName?` | profile |
| GET / POST | `/employees` | `name, mobile, designation?, address?, joinedOn?, permissions?` | lender only; POST answers with the temporary password (shown once) |
| POST | `/employees/assign` | `borrowerIds[], employeeId` (null = nobody) | borrowers with all their loans; moves them from another employee |
| GET | `/staff/home`, `/staff/borrowers?view=all\|today\|overdue`, `/staff/borrowers/:id` | | employee only: assigned borrowers, EMIs due and late; never interest, principal or the total left |
| POST | `/staff/borrowers` | `name, mobile, aadhaar?, pan?, address?, confirmNew?` | employee only, if `addBorrower` is on: saved at once and given to them, `addedBy` on the lender's borrower. 409 `BORROWER_EXISTS` (Aadhaar / PAN in use) or `BORROWER_MOBILE_EXISTS` (`confirmNew: true` goes on); never says whose |
| POST | `/staff/loans/:loanId/collections` | `amount, date?, mode, purpose?, note?`, header `Idempotency-Key` | employee only: money collected, receipt `C-0001`; waits for the lender, the loan does not change. While one waits, no more than what is due now in all (`ALREADY_COLLECTED`) |
| GET | `/staff/reports?type=expected\|overdue\|penalty&from=&to=&scope=&show=` | | employee only, if `downloadReports` is on: the lender's report, of their own borrowers. No balance, no dealer; dates stop at the end of this month |
| GET | `/staff/collections?status=&before=` | | the employee's own collections, newest first |
| POST | `/staff/collections/:id/cancel` | | only while pending |
| GET | `/collection-requests?status=&employeeId=&loanId=&cursor=` | | lender only: employees' collections (default pending, oldest first), and what each employee has waiting; a waiting one has `aboveDue`, the part that is more than what is due on the loan now |
| POST | `/collection-requests/:id/approve` | | saves the payment on the day it was collected (`R-0001`, `collectedBy`) |
| POST | `/collection-requests/:id/reject` | `reason` | the loan does not change |
| GET | `/employees/late-borrowers` | | late borrowers by days late (`buckets`, `items`: borrower, `bucket`, `days`, `lateAmount`, `lateLoans`, `collector`). One section per borrower: that of their most late loan |
| GET / PATCH | `/employees/:id` | any of the fields above (null removes) | |
| POST | `/employees/:id/disable`, `/enable`, `/reset-password` | | disable and reset log the employee out everywhere |

Mobile: 10 digits starting 6–9 (`+91` / spaces are cleaned). Password: 8–72 characters.
Login and register are limited to 20 tries per 15 minutes per IP.

### Borrowers
| Method | Path | Body / query |
|---|---|---|
| POST | `/borrowers` | `name, mobile, aadhaar?, pan?, address?{line, landmark, city, district, state, pincode}, notes?, confirmNew?` — 409 `code: BORROWER_DELETED` if a deleted borrower has the same Aadhaar / PAN / mobile (`confirmNew: true` skips only the mobile match) |
| GET | `/borrowers` | `search?` (name / mobile / city / a vehicle or chassis number on their loans), `limit?`, `cursor?`, `status?` (`active` default, or `deleted`); each live item has `vehicleNumbers[]` (numbers on their loans, for searching the list on the phone) |
| GET | `/borrowers/:borrowerId` | includes `history` (edits, delete, restore; Aadhaar/PAN masked) |
| PATCH | `/borrowers/:borrowerId` | any field; `null` removes an optional field; only real changes go to `history` |
| DELETE | `/borrowers/:borrowerId` | 409 `BORROWER_HAS_ACTIVE_LOANS` if a loan is active; no loans ever → erased (`result: deleted`); only closed loans → hidden (`result: archived`); 409 `BORROWER_CHANGED` if a loan was made for them while deleting (try again) |
| POST | `/borrowers/:borrowerId/restore` | brings back an archived borrower; body may carry changed fields |
| GET | `/borrowers/:borrowerId/loans` | `status?`, `limit?`, `cursor?` |

- Aadhaar: 12 digits, not starting 0/1, Verhoeff check digit. PAN: `ABCPE1234F` format.
- The same Aadhaar or PAN can't be used twice in one owner's book (409).
- Each borrower comes with `loans: { activeCount, totalOutstanding }`.

### Loans
| Method | Path | Body / query |
|---|---|---|
| POST | `/loans/preview` | same body as create, `borrowerId` optional; nothing is saved |
| GET | `/loans/next-number` | → `{ loanNumber: "Loan-13" }` for the form |
| POST | `/loans` | see below; header `Idempotency-Key` (8–100 chars) recommended. Optional `purpose` (`e_rickshaw` \| `battery` \| `two_wheeler` \| `self_finance` \| `business` \| `mobile` \| `other`), `purposeOther` (with `other`, ≤ 40), `asset: { vehicleNumber?, chassisNumber?, details? }` → `{ loan, warnings[] }` (warning `VEHICLE_NUMBER_IN_USE` / `CHASSIS_NUMBER_IN_USE` when another open loan has the number; the loan is still made) |
| GET | `/loans` | `status?`, `borrowerId?`, `search?` (borrower name / mobile / loan number / vehicle or chassis number, any spacing or case), `numberPending=true?` (open E-rickshaw / Two-wheeler loans with no vehicle number yet), `limit?`, `cursor?` (no schedule in the list) |
| GET | `/loans/counts` | → `{ counts: { active, closed, cancelled }, numberPending }` |
| GET | `/loans/:loanId` | `asOf?` (YYYY-MM-DD, default today) |
| PATCH | `/loans/:loanId/asset` | `purpose?`, `purposeOther?`, `vehicleNumber?`, `chassisNumber?`, `details?` (null clears). Only these — money never changes. Not for cancelled loans (409 `LOAN_CANCELLED`). Each change goes into `assetHistory` → `{ loan, warnings[] }` |

There is **no edit or delete** for a loan (owner decision P8).

### Payments (per loan)
| Method | Path | Body |
|---|---|---|
| POST | `/loans/:loanId/payments/preview` | `amount, date?` → the split (charges / penalty / interest / principal / per kisht), `dueBefore`, `dueAfter`, `closesLoan`; nothing saved |
| POST | `/loans/:loanId/payments` | `amount, date? (default today), mode (cash\|upi\|bank\|other), note?`; header `Idempotency-Key` recommended → `{ payment, loan }` |
| POST | `/loans/:loanId/payments/:paymentId/undo` | `reason` — only the latest payment, within 7 days |
| GET | `/loans/:loanId/settlement` | `date?` → what closing today takes: `charges, penalty, interest, principal, total, maxDiscount` |
| — | payments (collect, settle) | Every payment response and history entry has `purpose` (kisht / penalty / settle), `receiptNo` ("R-0001", per lender, never reused) and `balanceAfter` `{ kishteLeft, penaltyLeft, charges, total, closed, late: { amount, count }, nextDue }` (null for payments saved before receipts). Collect / preview body takes `purpose`: `kisht` (default; never pays penalty) or `penalty` (penalty only, any part) |
| POST | `/loans/:loanId/settle` | `discount (on interest left, default 0), date?, mode, note?`; `Idempotency-Key` → `{ payment, loan }`, loan closed. Undo of this payment brings the discount back |
| POST | `/loans/:loanId/cancel` | `reason` — only while the loan has no payment (undone ones do not count); status `cancelled`, owes nothing, out of all totals, kept in history. 409 `LOAN_HAS_PAYMENTS` / `LOAN_CANCELLED` |
| POST | `/loans`, `/loans/preview` | New loans: **EMI or One-time with flat interest only** (owner, 5 Dec 2026). Byaj → 400 `LOAN_TYPE_NOT_OFFERED`; reducing → 400 `INTEREST_TYPE_NOT_OFFERED`. Old loans keep working. `ALLOW_OLD_LOAN_TYPES=true` turns the old types back on (tests use it) |
| GET | `/loans/:loanId/statement` | `{ asOf, loan (with kishte, interestSummary, principalPaid, kishteLeft, penaltyLeft), transactions (oldest first, undone payments marked), received { count, amount, interest, principal, penalty, charges, discount } }` |
| GET | `/borrowers/:borrowerId/statement` | `scope=all|open` (default all) → `{ asOf, scope, borrower, loans: [same as above], totals }`; cancelled loans never; a deleted borrower too |
| GET | `/collections` | `view=today\|overdue\|upcoming` (default today), `days` 1–31 (default 7, for upcoming), `search?`, `limit` (1–100, default 30), `cursor` (the `nextCursor` of the page before) → `{ asOf, summary: { today, overdue, upcoming, collectedToday }, total, items: [{ loan, overdue, dueToday, upcoming, charges, collectNow }], nextCursor }` (open loans only; summary and total are not narrowed by paging) |
| GET | `/collections/dues` | By date (client req. #2): `mode=collect\|overdue` (default collect), `from?`, `to?` (YYYY-MM-DD, at most 1 year; collect default today; overdue default every late kisht, never past yesterday), `search?` (name / mobile / loan no. / vehicle or chassis no.), `limit?`, `cursor?` → `{ asOf, mode, from, to, total: { loans, kishte, amount }, items: [{ loan, kishte: [{ no, dueOn, left, late }], firstDueOn, lastDueOn, daysLate, amount }], nextCursor }` — kisht only (penalty apart); one item per open loan |
| GET | `/dashboard` | Home numbers → `{ asOf, loanBook: { total, principal, interest }, activeLoans, borrowers: { total, withOpenLoans }, dueToday, overdue, upcoming (+days), collectedToday, collectedThisMonth, givenThisMonth, numberPending, recentLoans[5] }` (`/dashboard/summary` = same) |
| GET | `/reports/kamai` | `period=month\|year` (default month), `year?` (month view) → `{ asOf, period, year, years: { first, last }, bars: [{ key, label, from, to, current, future, interest, charges, penalty, total, expected }], total }` — cash basis, principal never counted |
| GET | `/reports/par` | `bucket?` (current, 1-30, 31-60, 61-90, 91-180, 180+), `search?` → `{ asOf, loanBook: { amount, count }, par: [{ days: 1\|30\|90, count, amount, percent }], buckets: [{ key, label, count, overdueAmount, balance, percent }], bucket, items: [{ loan, days, bucket, overdueAmount, balance }] }` — balance = all still owed (P11) |
| GET | `/reports/monthly` | `month?` (YYYY-MM, default this month) → `{ asOf, month, label, from, to, current, future, firstMonth, lastMonth, collected: { principal, interest, penalty, charges, total }, profit, payments, loans }` — money received in that month (payment date, undone payments left out) for the Graphs pie; amounts cut at payout are not here (they are in `/reports/kamai`) |
| GET | `/reports/employees` | `from`, `to` (at most 1 year), `who?` (`all`, `self` = the lender, or an employee id) → `{ report: { asOf, from, to, people: [{ id, name, active, received, byMode, waiting, rejected }], totals, rows } }` — who collected how much, by collection date. `received` = payments on loans (undone left out), so all together equal the collection report; the lender's own payments are the row with `id: null`. `rows` only with `who` |
| GET | `/reports/statement` | `type=expected\|collection\|lent\|overdue\|interest\|penalty`, `from`, `to` (YYYY-MM-DD, at most 1 year; not used for overdue / interest / penalty), `scope=open\|all` (interest / penalty only, default open) → `{ type, asOf, from, to, rows, totals }` (+ `scope` and `customers[]` subtotals for interest / penalty) — rows for the report PDF and Excel files | Every loan row also has `purpose`, `purposeOther`, `vehicleNumber` (null on older loans).
| POST | `/loans/:loanId/penalties` | `action (add\|waive), amount, kishtNo (EMI / one-time), reason`; optional header `Idempotency-Key` (same key + same change → no second change, 200 "Already saved"; other change → 409 `PENALTY_ALREADY_SAVED`) → `{ loan }` |
| GET | `/loans/:loanId/transactions` | the ledger, newest first: disbursal, payments, undos, penalty added / waived (`canUndo` on the payment that can be undone) |

**Penalty:** the loan's rule (`penalty.amount` per late kisht / byaj month, `graceDays`) is applied
**once** to every kisht not fully paid by its due date + grace days. It is worked out from dates,
never stored, so a back-dated payment that cleared the kisht in time removes it and an undo brings it
back. Kisht responses show `penalty` (automatic + added), `penaltyAuto`, `penaltyAdded`, `penaltyPaid`,
`penaltyWaived`; byaj loans show `byajPenalty { lateMonths, total, paid, waived, due }`. Waiving more
than is left → 400.

Rules: charges still to collect first, then the oldest kisht (penalty → interest → principal), rest
to the next kisht; byaj loans: charges → penalty → byaj up to the payment date → principal. More
than is due → 400. Date not in the future, not before the loan date, not before the last payment.
Paying everything closes the loan (`status: closed`); a closed loan refuses payments (409
`LOAN_CLOSED`). Loan update and ledger entry are saved in one database transaction (needs a replica
set: Atlas is one; tests use an in-memory replica set).

**Create body** (rupees and %, dates `YYYY-MM-DD`):
```jsonc
{
  "kind": "emi",                 // emi | one_time | byaj
  "borrowerId": "…",
  "principal": 100000,
  "givenOn": "2026-12-03",       // not in the future
  "loanNumber": "Loan-50",       // optional; default Loan-<next>; 409 LOAN_NUMBER_TAKEN if used
  "interest": { "mode": "rate", "method": "flat", "ratePercent": 18, "ratePer": "loan" },
  //   mode: rate | amount | none; method: flat | reducing; ratePer: loan | year | month | week
  //   mode amount: { "mode": "amount", "amount": 15000 }
  //   byaj: { "ratePercent": 2, "ratePer": "month|year", "method": "reducing|flat" }
  "upfrontInterest": false,      // flat only
  "emi": { "count": 12, "frequency": "monthly", "weekdays": [1,2,3,4,5,6], "firstDueOn": "2027-01-03" },
  "dueOn": "2027-03-03",         // one_time only
  "charges": [{ "name": "Processing fee", "percent": 2.5 }],   // or "amount"
  "chargesCollection": "deduct", // deduct (from payout) | separate
  "penalty": { "amount": 590, "graceDays": 0 },               // ₹ per missed kisht, once
  "note": "…"
}
```
A body without `kind` is the older byaj shape (`principal, ratePercent, ratePeriod, interestType, startDate`).
Same `Idempotency-Key` again → 200 with the first loan (no second loan).

EMI / one-time responses include `installments[]` (each with `status`: upcoming | due | overdue | paid,
`paid`, `due`), `installmentAmount`, `lastInstallmentAmount`, `interestTotal`, `installmentsTotal`,
`payout`, `charges`, `closesIn`, `totalOutstanding`.
Every loan (all kinds) also has progress as of today: `percentRepaid`, `overdueCount`, `overdueAmount`,
`daysOverdue` (from the oldest late kisht / byaj month), `nextDue { no, dueOn, amount }`. A kisht due
today is not late yet.
Byaj loan details return `principalOutstanding`, `interestAccrued`, `totalOutstanding`, `monthlyInterest`,
`daysElapsed` as of the given date. Maths rules: `trackers/working_on/LOANS_EMI_COLLECTIONS_TRACKER.md` section 3.

**Interest rule:** simple interest, day-wise, 30-day month.
`interest = principal × rate% × days ÷ 30` (a yearly rate is divided by 12). Rounded to the paisa.
Example: ₹50,000 at 2% per month → 30 days = ₹1,000; 365 days = ₹12,166.67.

## Postman order

1. `GET /health`
2. `POST /auth/register` → save `data.accessToken`, `data.refreshToken`
3. `POST /auth/login`
4. `GET /auth/me`
5. `POST /borrowers` → save `data.borrower.id`
6. `GET /borrowers`
7. `POST /loans/preview` (check the numbers) → `POST /loans` → save `data.loan.id`
8. `GET /loans/:loanId?asOf=2027-11-01`
9. `POST /auth/refresh`, `POST /auth/logout`
10. Any protected request without a token → 401

Save the token after login (Tests tab): `pm.environment.set("accessToken", pm.response.json().data.accessToken);`

## Notes

- Aadhaar and PAN are stored as **plain text** (decision of 30 Nov 2026). Encrypting them at rest
  before real customer data goes in is recommended; see the tracker.
- Tests use `mongodb-memory-server`; the first run downloads a MongoDB binary.
