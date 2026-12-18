# Dealer (Assigned to), grace days, report columns, risk PDFs, logout fix — tracker

Status: **All 3 phases built and tested locally — not committed / deployed (owner commits after all items). Next: commit, deploy backend, new APK, phone checks (1.3, 2.4, 3.5).**

Client requirement set received 16 Dec 2026 (5 items). App text is **professional English only**
(owner, 16 Dec 2026) — no Hinglish on any screen, PDF or Excel.

## 1. Ask (5W + H)

| | |
|---|---|
| **What** | (1) "Assigned to" on every loan: AK Finance or Other (typed dealer name), shown in PDF / Excel, and reports filterable by it. (2) Borrower address (short) and "Loan for" in PDF / Excel. (3) When the first EMI is moved later, an option to keep the EMI the same (grace) instead of charging interest for the extra days. (4) A download button per "Late by days" bucket in Risk, giving a PDF of only that bucket. (5) The app logs out by itself while in use. |
| **Why** | Dealers bring loans and the owner settles with each dealer; field staff need the address; grace is given to customers often and the EMI must not change; risk follow-up is done bucket by bucket; logouts stop work. |
| **Where** | Give loan form + preview, loan page, loans list, reports (PDF + Excel), Risk (PAR) view, auth (app + backend). |
| **When** | Now; the client is using the live app (backend on Render `hisaab-book-bhxc`). |
| **Who** | The lender (client) and staff using the app; owner (developer) signs off. |
| **How done** | Each item in section 5 checked on a phone against the live backend, all tests pass, no money number of any existing loan changes. |

## 2. What is there today (read only, evidence)

- **Purpose:** `purpose` + `purposeOther` on the loan (`loan.model.js:150-151`) — the same
  "list + Other (type it)" pattern item 1 needs.
- **Reports:** "For" column already in Expected, Collection, Lent, Overdue, Interest / Penalty
  (`report_tables.dart:218` …). **Missing** in Risk → "Late loans". **Address** is stored on the
  borrower (`borrower.model.js` `address.line / landmark / city / district / state / pincode`) but
  is **not sent** in any report row.
- **Grace (item 3) — root cause:** flat interest is charged for the days from the loan date to the
  **last** due date (`engine/schedule.js:280`, `interestDays`). Moving the first EMI 10 days later
  moves the last EMI 10 days later → 370 days of interest:
  10,000 × 5% × 370 / 30 = 6,166.67 → 16,166.67 / 12 = **1,347.22** (client's number).
  "Rate on loan amount" and fixed-amount interest do not depend on days, so their EMI does not
  change (client's 1 lakh / 18% example). Reducing EMI uses the rate per kisht, not dates.
  The schedule is built **only** in the backend (`buildSchedule`, used by `loan.service.js`) and the
  installments are **saved on the loan** (`loan.model.js:91`) — old loans never recalculate.
- **Risk:** the PAR API already filters by bucket (`par.service.js:16-31`, `ParReport.bucket`);
  the app already lists a bucket's loans on tap. PDF builder exists (`report_pdf.dart`).
- **Logout (item 5) — root cause:** access token lives 15 min (`JWT_ACCESS_EXPIRES_IN=15m`), each
  refresh token works once, and a reused refresh token **revokes every session**
  (`auth.service.js:80-83`). If the server rotated the token but the phone never got the answer
  (Render free plan waking up — the first refresh after 15 idle minutes is exactly when it sleeps —
  20 s app timeout, weak network, app sent to background), the phone keeps the old token, the next
  refresh is seen as theft, and every device of that account is logged out. The app side already
  shares one refresh between parallel requests (`dio_client.dart:197`).

## 3. Design

### Item 1 — Assigned to (dealer)
- Loan field `assignedTo`: `{ kind: 'self' | 'other', name }`. Give loan form: "Assigned to"
  with **AK Finance** (default) and **Other** → text field "Dealer name" (required, max 60).
  No saved dealer list at entry (owner, 16 Dec 2026: the list would get too long).
- `self` shows the lender's business name (AK Finance); old loans (no field) show the same.
- Stored also as a normalised key (trimmed, lower case, single spaces) so "Sharma Motors " and
  "sharma motors" filter together.
- Can be corrected later through the existing narrow edit (`PATCH /loans/:id/asset`, money
  untouched), with a history line.
- **Reports filter** (owner, 16 Dec 2026: yes): an "Assigned to" filter on loan-row reports
  (Expected, Collection, Lent, Overdue, Interest, Penalty, Risk). Choices = AK Finance + dealer
  names already used on loans (taken from the data, so no typing, no list to maintain). The filter
  shows in the PDF / Excel header ("Assigned to: Sharma Motors").
- New column "Assigned to" in those PDF / Excel reports.

### Item 2 — Address + Loan for
- Report rows carry a **short address**: `city` (else `line`), plus `district` when different —
  e.g. "Rampur, Bareilly". Full address stays on the borrower page.
- "Loan for" column added to Risk → Late loans (others already have it).

### Item 3 — Grace days (agreed UI, owner 16 Dec 2026; English text)
When the chosen first EMI date is later than the normal one (loan date + 1 month / 1 week / next
collection day), the form shows:

> **First EMI is 10 days later than usual**
> ◉ **Grace period — keep EMI the same** (₹1,333.33 × 12)
> ○ **Charge interest for the extra days** (₹1,347.22 × 12)

- Grace: interest days = normal days − grace days (here 370 − 10 = 360). Due dates do not change
  (first EMI stays on 26 Jan).
- Saved on the loan: `graceDays` (number). Loan page and statement PDF show
  "Grace period: 10 days (no extra interest)".
- Shown only when it changes something: flat interest with a rate **per week / month / year**,
  EMI loans (monthly, weekly, daily). Hidden for rate on loan amount, fixed interest, no interest,
  reducing (EMI already independent of dates), byaj and one-time loans.
- First EMI **earlier** than usual: unchanged behaviour (fewer days of interest), no option.
- Default selection: **Grace** (owner Q-G1, to confirm).

### Item 4 — Risk bucket PDF
- A download icon on each "Late by days" row (1–30, 31–60, 61–90, 91–180, 180+). It fetches that
  bucket's loans (existing API filter) and opens the share sheet with a PDF titled
  "Late loans · 31–60 days". File: `akfinance_risk_31-60_<date>.pdf`. Not shown on empty buckets.
- App only; no backend change.

### Item 5 — Logout fix
- **Backend:** when a refresh token is used, keep it for a **reuse window of 2 minutes**
  (`rotatedAt`); a second use inside the window gets a fresh pair instead of "log out everywhere".
  Reuse after the window still revokes all sessions (theft protection kept).
- **Config:** `JWT_ACCESS_EXPIRES_IN` 15m → 1h (Render env var; fewer refreshes).
- **App:** connect / receive timeout 20 s → 60 s (Render wake-up takes 30–50 s).
- Note for the owner (not code): Render free plan sleeps after 15 min; a paid plan or a
  keep-awake ping removes the wait.

## 4. What am I missing (Step 4 sweep)

- [ ] **Deploy order:** backend first, then the new APK. The old APK keeps working with the new
      backend (all new fields optional).
- [ ] Receipt / statement PDFs go to the **borrower**: show "Assigned to" there or not? **Q-D2**
- [ ] Kamai (profit) report has no loan rows → no dealer filter there in this round.
- [ ] Loans list: also filter by "Assigned to"? (cheap once the field exists) **Q-D3**
- [ ] Excel keeps numbers as numbers; new text columns only.
- [ ] Wide tables: Address + Assigned to push more reports to landscape PDF pages — check each.
- [ ] Grace on a daily loan with chosen weekdays: "normal first date" = next allowed collection day.
- [ ] Penalty / late days already run from the due dates → correct with grace, no change.
- [ ] Existing loans: no field, no change; tests compare old loans' numbers before/after.
- [ ] Two Render services exist (`bhxc` live, `cs0p` old). Only `bhxc` gets the deploy; `cs0p`
      should be suspended to avoid confusion (owner).
- [ ] `WORK_LOG.md` and a project `CLAUDE.md` do not exist in this repo yet (WORKING_WITH_CLAUDE.md
      setup steps 1 and 4).

## 5. Phases and steps

**Phase 1 — Logout fix** (exit gate: no logout in a day of normal use on the client's phone)
- [x] 1.1 Backend reuse window + tests (reuse inside window ok; after window revokes; normal
      rotation unchanged). `auth.repository.js` (`rotateSession`, `REUSE_WINDOW_MS`),
      `auth.service.js`, `user.model.js` (`rotatedAt`), `env.js` + `.env.example` (access 1h).
      6 new / changed tests in `auth.test.js`, 1 changed in `auth_more.test.js` (parallel refresh
      now 200 + 200, by decision). 5 new tests fail on the old code, pass on the new.
      Backend suite: 723 / 723 pass.
- [x] 1.2 App timeouts 60 s (`api_end_point.dart`) + `test/api_timeout_test.dart`.
      `flutter analyze` clean, 360 tests pass.
- [ ] 1.3 Deploy backend; set `JWT_ACCESS_EXPIRES_IN=1h` on Render `bhxc`; new APK
- Sign-off: ______ / ______ / ______

**Phase 2 — Grace days** (exit gate: the client's two examples give ₹1,333.33 × 12 and
₹9,833.33 × 12 with a later first EMI; old loans unchanged)
- [x] 2.1 Engine (`schedule.js`): `emi.firstDueGrace`; with grace the interest days are those of the
      usual schedule (so every EMI equals the usual one), dates stay as chosen. Returns
      `firstDueLateDays`, `graceMatters`, `graceDays`.
- [x] 2.2 API: validation `firstDueGrace` (boolean, optional — older apps unchanged); loan field
      `firstDueGraceDays` (named apart from the penalty's `graceDays`); every loan response has
      `firstDueGraceDays`; preview adds `firstDueChoice` { lateDays, grace, withGrace, withoutGrace }
      only when the choice changes the interest.
      `tests/loan_first_due_grace.test.js`: 17 tests (client's 2 examples, per year / week / month,
      monthly / weekly / daily Mon–Sat, upfront, reducing, fixed amount, earlier first EMI, older
      app, bad value). All 17 fail on the old code. Backend suite 740 / 740.
- [x] 2.3 App: `LoanDraft.firstDueGrace` (default true), `LoanPreview.firstDueGraceDays /
      firstDueChoice / firstDueGraceText`, new `first_due_grace_choice.dart` under "First EMI on",
      "Grace period: 10 days (no extra interest)" on review, loan page and statement PDF.
      `test/loan_first_due_grace_test.dart` (7 tests); `loan_create_test.dart` expectation now
      includes `firstDueGrace`. Analyzer clean, 367 tests pass.
- [ ] 2.4 Manual check on a phone (after deploy): Give loan ₹10,000, 5% per month, 12 monthly,
      loan date 16 Dec, First EMI on 26 Jan → card "First EMI is 10 days later than usual", Grace
      selected, ₹1,333.33 × 12; tap "Charge interest" → review shows ₹1,347.22; save with Grace →
      loan page and statement show "Grace period: 10 days (no extra interest)". Rate "on loan
      amount" → no card.
- Sign-off: ______ / ______ / ______

**Phase 3 — Assigned to + report columns + risk PDFs** (exit gate: a dealer's loans filter
correctly in every listed report, PDF + Excel show Assigned to / Address / Loan for, each bucket
downloads its own PDF)
- [x] 3.1 Backend: new `loan.dealer.js` (tidy name, lower-case key, filter, names used) and
      `utils/address.js` (`shortAddress`: city or first line, + district). Loan fields
      `assignedTo` / `assignedToKey` (+ partial index); create, preview, every loan answer,
      `PATCH /loans/:id/asset` (with history); `GET /loans?assignedTo=`; new
      `GET /loans/dealers`. Reports: `assignedTo` filter on every statement report and Risk
      (Risk: book, buckets and list all narrowed); rows carry `assignedTo` + `address`; Risk /
      overdue loans carry `borrower.address` (collections screen unchanged). Isolation sweep:
      new route listed, A's dealer name checked as a secret. `tests/loan_dealer.test.js` (18).
      Backend suite 758 / 758.
- [x] 3.2 App: "Assigned to" (AK Finance / Other + Dealer name, required under Other) on Give
      loan, review, loan page ("LOAN DETAILS"); edit sheet "Assigned to, purpose & vehicle"
      (back to AK Finance = null); history line "Assigned to: AK Finance → Sharma Motors".
      `test/loan_dealer_test.dart` (10, incl. Loans list).
- [x] 3.3 App: Download reports → "Assigned to" dropdown (All / AK Finance / dealers used) for
      every statement report and Risk; printed under the title. Columns Address + Assigned to in
      all 6 statement reports; Risk "Late loans": Address, For, Assigned to. Loans tab: "Assigned
      to: All" chip with a list (Q-D3). Tests: `test/report_dealer_test.dart` (14); old column
      positions updated in `interest_penalty_report_test.dart` and `report_excel_test.dart`
      (dropdown option is "All" so it never clashes with the "All loans" scope chip).
- [x] 3.4 App: Risk → download icon on each late bucket with loans (not "Not late", not empty);
      PDF "Late loans · 31–60 days" with only that bucket's loans; file
      `akfinance_risk_31-60_<date>.pdf` ("180+" → "180plus"). `test/par_bucket_pdf_test.dart` (5).
      App suite 396 pass, analyzer clean.
- [ ] 3.5 Phone checks (after deploy): Give loan with Other → "Sharma Motors"; loan page shows it;
      edit it back to AK Finance; Loans tab chip filters; Download reports → Lent / Collection /
      Overdue / Risk with "Sharma Motors" → only those loans, "Assigned to: Sharma Motors" under the
      title, Address column filled for borrowers with an address; Risk → 31–60 download icon →
      PDF with only those loans.
- Sign-off: ______ / ______ / ______

## 6. Tests (every step)
Backend: `npm test` (Jest + in-memory MongoDB — never the live database). App: `flutter analyze`
+ `flutter test`. Each fix gets a test that fails before and passes after.

## 7. Rollback
- Backend: Render → service `bhxc` → Deploys → redeploy the previous commit. New fields are
  optional; old data is untouched (no migration).
- Access token: set `JWT_ACCESS_EXPIRES_IN` back to `15m`.
- App: the client reinstalls the previous APK (keep a copy).

## 8. Decisions
- 16 Dec 2026, owner: dealer typed under Other, no saved list at entry.
- 16 Dec 2026, owner: reports filterable by dealer — yes.
- 16 Dec 2026, owner: short address in reports — yes.
- 16 Dec 2026, owner: grace shown as an option when the first EMI is moved later — yes.
- 16 Dec 2026, owner: app text in professional English only.
- 16 Dec 2026, owner: plan approved; Q-G1 grace selected by default — yes; Q-D2 no "Assigned to"
  on the borrower's receipt / statement; Q-D3 "Assigned to" filter on the Loans list — yes.

## 9. Open questions
- None open.

## 10. Log
- 16 Dec 2026: requirements received; read-only investigation done (root causes for items 3 and 5
  found with code evidence); plan written.
- 16 Dec 2026: plan approved. Phase 1 steps 1.1 + 1.2 built with tests; all suites pass.
- 17 Dec 2026: Phase 2 built with tests (backend 740, app 367 pass). A `dart format` run touched
  5 unrelated files; reverted, only planned files changed.
- 17 Dec 2026: Phase 3 built with tests (backend 758, app 396 pass). Old report tests updated for
  the two new columns. `dart format` reformatted one unrelated line in report_tables.dart; restored.
