# Correct a saved loan (before any payment) — tracker

Status: **Built and tested locally — not committed / deployed. Next: commit, deploy, phone check (4.3).**

## 1. Ask (5W + H)
- **What:** after saving a loan, fix a mistake in it (amount, date, interest, EMIs, charges,
  penalty, purpose, dealer …) without cancelling it and making a new one.
- **Why:** the client finds typing mistakes after saving; today the only way is Cancel + a new
  loan with a new number.
- **Where:** loan page menu → "Correct loan" → the Give loan form, filled in → review → save.
  Backend `PUT /loans/:loanId`.
- **Who:** the lender; owner signs off.
- **How done:** a loan with no payment can be corrected, keeps its id and loan number (unless the
  lender types another free one), gets a new schedule, and shows what changed in its history;
  a loan with any payment / penalty change cannot.

## 2. Today (read only)
- Decision P8: a saved loan's money never changes (`loan.routes.js`). Only purpose / vehicle /
  dealer can be edited (`PATCH /loans/:id/asset`, with history).
- Cancel (`payment.service.js` `cancelLoan`): only with no (live) payment; transaction +
  optimistic check on `updatedAt`.
- The ledger has a DISBURSAL transaction per loan (date = loan date, amount = payout).

## 3. Design
- **Allowed only when:** loan is active, EMI or one-time (not old byaj loans), and its ledger has
  **nothing but the disbursal** — no payment (not even an undone one: a receipt was given), no
  penalty added or waived by hand. Otherwise 409 `LOAN_HAS_ACTIVITY` with a clear message.
- **Same rules as Give loan:** same body and validation as `POST /loans`, same maths
  (`buildLoanFields`), loan types on offer only. The borrower cannot change (400).
- **Kept:** `_id`, owner, borrower, created time, idempotency key, history. Loan number kept, or a
  typed new one if free.
- **Changed:** everything else is rebuilt from the form (fields no longer used are removed).
  The disbursal transaction gets the new date and payout.
- **History:** one entry with every changed item (Amount, Loan date, Interest, EMIs, First EMI,
  Charges, Penalty, Loan number, purpose / dealer / vehicle …), shown in the loan's "Changes" list.
- **Safe:** one database transaction + the `updatedAt` check, so a payment at the same moment
  cannot slip in. Sending the same correction twice changes nothing the second time.
- **App:** menu item "Correct loan" (active, no EMI paid, not byaj) opens the Give loan form
  filled from the loan (borrower fixed); title "Correct Loan-5"; save → "Loan-5 corrected".

## 4. Steps
- [x] 4.1 Backend: new `loan.correct.js` + `PUT /loans/:loanId` (createLoanSchema).
      `tests/loan_correct.test.js` (11): fixed in place (id, number, createdAt kept; ledger
      disbursal date + amount follow; list and lent report), dropped fields removed (dealer,
      grace, charges, purpose), payment / undone payment / manual penalty → 409
      LOAN_HAS_ACTIVITY, cancelled → 409, other borrower → 400, loan number free / taken, same
      correction twice, bad form leaves the loan, payments after it, other lender 404.
      Isolation sweep lists the route. Old P8 test now: partial PUT → 400 (loan unchanged).
      Backend suite 775 / 775.
- [x] 4.2 App: `LoanPreview` reads weekdays / chargesCollection / upfrontInterest;
      `loan_correction.dart` (`draftFromLoan`, `usualFirstDue` — the usual first EMI stays
      automatic, so a 31 Jan loan is not re-anchored on the 28th); `CreateLoanCubit(correcting:)`
      keeps the number and borrower, saves with `correctLoan`; form boxes and charges filled;
      title "Correct Loan-5", button "Save correction", snack "Loan-5 corrected"; loan page menu
      "Correct loan" only for active, non-byaj loans with nothing paid.
      `test/loan_correct_test.dart` (8). App suite 404 pass, analyzer clean.
- [ ] 4.3 Phone check after deploy
- Sign-off: ______ / ______ / ______

## 5. Rollback
Redeploy the previous backend on Render; reinstall the previous APK. No data migration.

## 6. Log
- 18 Dec 2026: owner chose option 1 (correct only before any payment). Plan written.
- 18 Dec 2026: built with tests (backend 775, app 404 pass).
