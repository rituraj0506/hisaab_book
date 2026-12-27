# Employee panel — plan and tracker

Status: **Features 1 to 5 built and tested locally. 1 to 4 committed (a0c1c93), 5 not yet; nothing deployed. Next: owner's phone checks (Phase 1 and 2 gates), then Feature 6.**

Flow: WORKING_WITH_CLAUDE.md. Owner: Kishan (signs off). App text: professional English.
Words used here: **lender** = the client (AK Finance), **employee** = the person who collects for them.

## 1. The ask (5W + H), 25 Dec 2026

| | |
|---|---|
| **What** | The lender adds employees and gives each a login. An employee sees only the borrowers and features given to them, collects money and gives a receipt. The collection reaches the loan only after the lender approves it. The lender sees who collected how much, and can hand out late borrowers by days late (e.g. 31–60). |
| **Why** | The lender does not collect everything personally; employees must not see the whole business (interest, principal, profit, other borrowers). |
| **Where** | Same app, same login page: the lender gets an Employees section, an employee gets a small home of their own. Backend: new routes, plus a role check on every existing route. |
| **When** | Now. No date given. The client already uses the live app. |
| **Who** | Lender and their employees. Borrowers get the receipt. Owner signs off. |
| **How (done)** | An employee logs in on their own phone, sees only assigned borrowers, collects; the loan does not move; the lender approves; the loan, receipt and reports are right. |

## 2. What the code does today (read-only check, 25 Dec 2026)

- There is only one role, `owner` (`constants/roles.js`). Every route uses `requireAuth` and treats
  the logged-in user's id as the owner of the data. **No route checks the role**, so an employee
  login without a role check could use every lender route (on an empty book of their own).
- `requireAuth` reads the user from the database on every call, so disabling an employee works at once.
- A payment is saved by `savePayment` in one database transaction, with a receipt number `R-0001`.
- Two facts of the payment rules shape the approval step:
  - a payment **cannot be dated before the loan's last payment**, so approvals must go oldest first;
  - a payment **above what is due is refused**, so waiting requests must count when a new one is made.
- Penalty is worked out **on the payment date**. Approving two days late with the original collection
  date does not add penalty to the borrower.
- `assignedTo` on a loan already means the **dealer**. The employee needs another name:
  `collectorId` in code, **"Collected by employee"** on screen. The two are never mixed.
- The receipt prints Penalty / Interest / Principal / Charges and what is left ("Where it went").
- Late buckets already exist in Risk (PAR): 1–30, 31–60, 61–90, 91–180, 180+.
- Adding a borrower can answer with the details of a deleted borrower. An employee must not get those.
- The database backup takes every collection, so new ones are included without a change.
- The app has PDF and share, but no push notifications.
- Baseline before any change: backend 825 / 825 tests, app 427 tests, analyzer clean.

## 3. Decisions (recommended answer first)

Decided by the owner, 25 Dec 2026: **D4** = no total left; **D6** = the lender assigns by days late (31–60,
61–90 …) and the employee sees only what was assigned; **D9** = count on Home. **D7** was built as
recommended (the owner raised no change). **D5** = the borrower is assigned, many at
once (e.g. 200 borrowers: 50 / 90 / 60 to three employees). D1, D2, D3 decided as recommended (25 Dec 2026). D8 decided as
recommended (26 Dec 2026).

| # | Question | Recommended | Other options | Needed before |
|---|---|---|---|---|
| D1 | How does a collection reach the loan? | **Request → lender approves → loan updated.** Approve means "I have got this money". | (b) Saved at once, lender checks at day end: faster, but wrong entries touch the loan. (c) No approval for trusted employees: can be added later as a switch per employee. | Feature 4 |
| D2 | What does the borrower get on the spot? | A **collection receipt** `C-0001`, marked "Subject to confirmation". After approval the usual `R-0001` exists on the lender's side. | Only one receipt, after approval: the borrower pays and gets nothing in hand. | Feature 4 |
| D3 | What is on the employee's receipt? | Lender, borrower, loan no., amount, date, EMI or Penalty, cash / UPI, employee name. **No** interest, principal, split or total left. | Also print the total left on the loan. | Feature 4 |
| D4 | What does an employee see on a loan? | EMI amount, due date, late EMIs, days late, penalty due, their own collections. **Never** interest, principal, profit, charges, Aadhaar, PAN. | Total left as well. | Feature 3 |
| D5 | Is a borrower assigned, or a loan? | **Borrower** (all their loans go along). One employee at a time. | Per loan. | Feature 2 |
| D6 | "Risk 31–60 days": what is assigned? | The lender opens the bucket, **selects borrowers and assigns them**. They stay with that employee until changed. | A rule: whoever enters 31–60 moves to that employee by itself. Borrowers would change employee as days pass. | Feature 7 |
| D7 | How does the employee get the login? | App makes a **temporary password**; the lender shares it on WhatsApp; the employee **must set their own** at first login. | Lender types a password. OTP login (needs a paid SMS service). | Feature 1 |
| D8 | A borrower added by an employee | Saved at once, assigned to that employee, "Added by" shown to the lender. No money is involved. Loans stay lender-only. | Needs approval too. | Feature 8 |
| D9 | How does the lender learn of a new request? | A **count on Home** and an Approvals page. | Phone notification (Firebase): a separate piece of work. | Feature 5 |

## 4. How it works

**Collection**

```
Employee collects ──> PENDING ──approve──> APPROVED  (payment saved, R-0001, loan updated)
                        │  └────reject───> REJECTED  (reason required, loan untouched)
                        └──employee cancels──> CANCELLED (only while pending)
Approved payment undone by the lender ──> shown as UNDONE
```

Rules:
1. A pending request changes **nothing** on the loan, the dashboard or any report.
2. Approving writes the payment and marks the request in **one** database transaction. A double tap
   or two phones can never create two payments.
3. The payment keeps the **collection date**, not the approval date.
4. Oldest first per loan. If a request can no longer be saved (e.g. the lender recorded a later
   payment), the lender sees why; the request stays pending so it can be rejected or resolved.
5. Pending requests of the loan count against what is due **now** (late + today), so the same EMI is not
   collected twice. An advance can be collected only while nothing waits on the loan.
6. While a loan has pending requests it cannot be settled, cancelled or corrected; the message says
   why. If the lender collects directly, the app warns that a request is waiting (double entry).
7. The same request sent twice (weak network) is saved once (`Idempotency-Key`, as payments do).
8. Mistakes are rejected and entered again; amounts are never edited.

**Access**

| | Lender | Employee |
|---|---|---|
| All existing routes | Yes | **Refused (403)**, except own profile, change password, logout |
| `/employees…`, `/collection-requests…` | Yes | Refused |
| `/staff/…` | Refused | Yes: only assigned borrowers and features switched on |

- Employee answers are built from an **allow-list** on the server. Interest and principal are never
  sent to the phone, so they are not merely hidden on the screen.
- A borrower not assigned to the employee answers 404, as another lender's borrower does today.
- Feature switches per employee: **Overview, Collect payment, Overdue / risk, Add borrower**. Checked
  on the server on every call.

**Data (only additions; no change to old records)**

| Where | New |
|---|---|
| `users` | role `employee`, `ownerId`, `designation`, `address`, `joinedOn`, `permissions`, `mustChangePassword` |
| `borrowers` | `collectorId`, `addedBy` |
| `collection_requests` (new) | owner, employee, borrower, loan, amount, date, mode, purpose, note, receipt `C-0001`, status, reason, decided at, payment id |
| `transactions` | `collectedBy` (employee id and name); empty = the lender |

## 5. Phases and features

Every feature: backend + tests → app + tests → full suites → owner checks on the phone → sign-off →
next one. One commit per feature, only when the owner says so.

### Phase 1 — Employees exist and see only their work
**Exit gate:** an employee logs in on a second phone and sees exactly the assigned borrowers; no
lender data can be opened with an employee login.

**Feature 1 — Add employee and login** (needs D7)
- [x] 1.1 Backend: role `employee`; lender-only check on every existing route.
- [x] 1.2 Backend: add, list, view, edit, disable / enable an employee; reset password. Fields: name,
      mobile (login id), designation, address, joining date.
- [x] 1.3 Backend: first login must change the password; every other call is refused until then.
- [x] 1.4 App: Employees list, add / edit form, share login on WhatsApp, reset, disable.
- [x] 1.5 App: login opens the employee home or the lender home by role.
- Tests: employee gets 403 on **every** lender route (added to the all-routes sweep test); lender B
  cannot see or change lender A's employee; mobile already used; disabled employee is out at once; a
  disabled lender's employees are out too; password never in a list, log or later answer; an account
  saved by an older app version still opens as lender.
- [ ] 1.6 Phone check (owner): add 2 employees → share → log in on another phone → change password → disable → the
  other phone is logged out.

**Feature 2 — Assign borrowers and features** (needs D5)
- [x] 2.1 Backend: assign / move / remove borrowers (one or many); feature switches per employee.
- [x] 2.2 App: "Assign borrowers" with search and multi-select; employee shown on the borrower;
      switches on the employee page.
- Tests: only own borrowers and own employees; moving takes effect at once; disabling an employee
  with borrowers warns and shows them as not assigned to an active person; dealer "Assigned to" unchanged.
- [ ] 2.3 Phone check (owner): "Select first…" 50 and assign; assign 3 borrowers, move 1 to another employee, look at both phones.

**Feature 3 — Employee home** (needs D4)
- [x] 3.1 Backend `/staff`: overview (borrowers, due today, late, collected today), borrower list and
      details, dues.
- [x] 3.2 App: employee home, My borrowers, borrower page with a call button, Account.
- Tests: no `interest`, `principal`, Aadhaar or PAN key anywhere in any `/staff` answer (whole answer
  searched); amounts equal the lender's screens; a feature switched off answers 403 and its tile is
  gone; no borrowers yet = a clear empty page.
- Phone check: same borrower on both phones, same EMI and days late.

### Phase 2 — Collect, receipt, approve
**Exit gate:** a week's test collections on the test account; the loan moves only on approval and
the totals match to the rupee.

**Feature 4 — Employee collects, receipt** (needs D1, D2, D3)
- [x] 4.1 Backend: collection request, `C-0001` numbers, cancel while pending, rules 1, 5, 6, 7.
- [x] 4.2 App: collect sheet, receipt PDF and WhatsApp text, My collections with status.
- Tests: loan, dashboard and reports unchanged while pending; double tap; more than due counting
  pending; future date; borrower moved away in between; closed loan; receipt PDF and text have no
  interest, principal or total left.
- Phone check: collect cash → share receipt → the lender's loan has not moved.

**Feature 5 — Approvals for the lender** (needs D9)
- [x] 5.1 Backend: list with filters, approve, reject with a reason, count for Home, `collectedBy` on
      the payment, rules 2, 3, 4.
- [x] 5.2 App: Home count, Approvals page (by employee), approve / reject, warning on direct collect.
- Tests: approving equals the same payment made by the lender (split, balance, receipt); two approvals
  at the same moment = one payment; approve and reject at the same moment = one wins; a failure in
  the middle leaves both the loan and the request unchanged; late approval adds no penalty; undo
  shows on the request; wrong order gives a clear message.
- Phone check: approve one, reject one; the employee's phone shows both results.

### Phase 3 — Reports, risk, add borrower
**Exit gate:** employee totals equal the lender's collection report for the same dates.

**Feature 6 — Who collected how much**
- [x] 6.1 Backend: per employee and dates: approved, pending, rejected, cash / UPI / bank, count;
      collections by the lender as their own row.
- [x] 6.2 App: Collection by employee, details per employee, PDF and Excel.
- Tests: sum of all rows = the existing collection report; undone payments left out; a disabled
  employee still shows in old dates; a moved borrower keeps old collections with the old employee.

**Feature 7 — Assign by risk (days late)** (needs D6)
- [x] 7.1 Backend: employee filter on PAR; assign the selected borrowers of a bucket.
- [x] 7.2 App: Risk → a bucket → select → Assign; employee sees their own late list by bucket.
- Tests: bucket edges 30 / 31 / 60 / 61; a borrower with two loans in two buckets; the employee's
  risk view has no loan book, balance or percent.

**Feature 8 — Employee adds a borrower** (needs D8)
- [x] 8.1 Backend: add (if switched on), assigned to that employee, `addedBy`.
- [x] 8.2 App: the borrower form for an employee; "Added by" on the lender's borrower page.
- Tests: duplicate or deleted borrower gives a plain message **without** that person's details;
  an employee cannot edit, delete or give a loan.

**Feature 9 — Download reports for an employee** (client, 26 Dec 2026)
- [x] 9.1 Backend `GET /staff/reports`: expected repayments, overdue, penalty; own borrowers only; switch
      `downloadReports`, off until the lender turns it on.
- [x] 9.2 App: the lender's Download reports page with these three reports, PDF and Excel.
- Tests: the same rows as the lender's report, own borrowers only; never the balance, dealer, interest or
  principal; dates stop at the end of this month; switched off = refused.
- [ ] 9.3 Phone check (owner): switch it on for one employee, download all three as PDF and Excel, compare one
  borrower with the lender's report.

### Later (not in this work)
Phone notifications, no-approval switch for trusted employees, cash hand-over register, employee
location or photo at collection, salary or commission, automatic moving by days late.

## 6. Risks to production and how they are held

| Risk | Held by |
|---|---|
| The role check locks the lender out | Existing 825 tests all run as a lender; accounts without a role count as `owner` |
| Approval touches the payment code | Lender payments keep the same path; existing payment tests must pass **unchanged** |
| An employee reaches lender data | Refused by default; the sweep test fails if a new route is not listed |
| New APK with the old server | **Backend first, then the APK** |
| Old APK with an employee login | Every page is refused by the server; employees need the new APK |
| Free Render server wakes slowly | Same 60 s wait as today; retry is safe (rule 7) |

**Rollback:** redeploy the previous backend on Render and reinstall the previous APK. New fields are
extra and old code ignores them. Two points:
- The old backend has no role check, so **disable all employees before rolling back**.
- Pending requests are not visible in the old version: decide them before rolling back.

Take a database backup (`npm run backup`) before each deploy. Tests use the in-memory database only.

## 7. Files (main ones)

- Backend, new: `modules/employees/`, `modules/staff/`, `modules/collection_requests/`, a role
  middleware, one test file per feature.
- Backend, changed: `roles.js`, `auth.middleware.js`, `user.model.js`, `auth.service.js`, every
  `*.routes.js` (one line each), `borrower.model.js`, `transaction.model.js`, `payment.service.js`,
  `par.service.js`, `tests/isolation_sweep.test.js`.
- App, new: `lib/features/employees/`, `lib/features/staff/`, `lib/features/approvals/`.
- App, changed: `user_model.dart`, `app_routes.dart`, `main.dart`, `api_end_point.dart`,
  `dashboard_page.dart`, borrower profile, PAR page, collect sheet.

## 8. Sign-off (who / date / notes)

- Plan and decisions D1–D9: ___ / ___ / ___
- Feature 1: ___ / ___ / ___
- Feature 2: ___ / ___ / ___
- Feature 3: ___ / ___ / ___ · **Phase 1 gate:** ___
- Feature 4: ___ / ___ / ___
- Feature 5: ___ / ___ / ___ · **Phase 2 gate:** ___
- Feature 6: ___ / ___ / ___
- Feature 7: ___ / ___ / ___
- Feature 8: ___ / ___ / ___ · **Phase 3 gate:** ___

## 9. Change log

- 25 Dec 2026: tracker created from the client's message; code checked read-only; baseline tests
  green (backend 825, app 427). No code changed.
- 25 Dec 2026: owner answered D4, D6, D9. To confirm before Feature 7: assign borrowers picked from a
  bucket (as planned) or the whole bucket at once.
- 25 Dec 2026: **Feature 1 built.** Backend: role `employee`, `requireOwner` on every lender route,
  `/employees` routes, temporary password; `tests/employees.test.js` (12) and one more test in the
  all-routes sweep. App: Employees tile and page, share login, first-login password page, an empty
  employee home (filled in Feature 3); `test/employees_test.dart` (9).
  With the role check taken off one router the sweep test fails, as it should.
  Notes: employees are turned off, never deleted (their collections must keep the name). An employee
  cannot change their own name (it goes on receipts). One mobile number = one account in the whole app,
  so a lender's number, or another lender's employee, cannot be added.
- 25 Dec 2026: owner explained Feature 2 (D5): 200 borrowers, 50 to one employee, 90 to the second, 60
  to the third. **Feature 2 built.** Backend: `borrowers.collectorId`, `POST /employees/assign` (up to
  500 a call, moves or takes back, kept in the borrower's history), counts per employee and "not
  assigned", feature switches (`permissions`); `tests/employee_assign.test.js` (8). App: Assign
  borrowers page (search, Not assigned / With them / All others, Select all, Select first N), switches in
  the employee form, "Collected by" on the borrower's page; `test/employee_assign_test.dart` (9).
  Notes: the switches are saved and sent to the employee now, and take effect from Feature 3. An
  employee whose login is off keeps their borrowers until the lender moves them, but gets no new ones.
- 25 Dec 2026: D4 decided by the owner: the total left is not shown to an employee. **Feature 3 built.**
  Backend: `/staff/home`, `/staff/borrowers` (all / today / overdue), `/staff/borrowers/:id`, only the
  employee's own borrowers, answers built from an allowed list; `tests/staff.test.js` (7). App: employee
  home, My borrowers / Due today / Overdue, borrower page with Call; `test/staff_test.dart` (7). New
  package `url_launcher` for the call button. Backend 853, app 452 (1 skipped), analyzer clean.
  Fixed on the way: the home crashed on opening (the loader read the page's messenger too early).
  Notes: "collected today" is not on the home yet; it comes with Feature 4, when employees can collect.
  The number of EMIs left is not sent, as it would give away the total. On a byaj-only or one-time loan
  the due amount is itself the byaj / the full due. Overdue switched off hides that list only: a
  borrower's own page still shows late EMIs.
- 25 Dec 2026: owner said yes to D1, D2, D3. **Feature 4 built.** Backend: `collection_requests`,
  `POST /staff/loans/:id/collections`, own list, cancel while pending, `C-0001` numbers; settle, cancel
  and correct are refused while a collection waits; `tests/staff_collect.test.js` (8). App: Collect on
  the borrower's page, receipt as PDF and text, My collections, "Collected today" on the home;
  `test/staff_collect_test.dart` (12). Backend 861, app 464 (1 skipped), analyzer clean.
  Notes: when an amount is too much the employee is told so, not how much is left. Money waiting on a
  loan is shown to whoever the borrower is assigned to, so nobody collects twice; it is not taken off
  the amounts due. An employee can still see and cancel their own after the borrower is moved or Collect
  payment is switched off. On loans that are not EMI loans the receipt says "Loan payment". If the
  lender takes a later payment, or closes the loan with one, a waiting collection can no longer be
  approved: Feature 5 must warn and explain (rules 4 and 6).
- 25 Dec 2026: Features 1 to 4 committed by the owner (a0c1c93). **Feature 5 built.** Backend:
  `/collection-requests` (list, approve, reject), `collectedBy` on the payment, status "undone" when the
  lender undoes it, count on the dashboard; `tests/staff_approve.test.js` (10). App: Approvals tile with
  the count on Home, Approvals page (what each employee has to hand over, approve, reject with a
  reason), warning in the lender's Collect sheet, "Collected by" in the loan's history;
  `test/approvals_test.dart` (8). Backend 871, app 474 (1 skipped), analyzer clean.
  Notes: approving again gives the same answer, never a second payment. Collections of one loan are
  approved in date order; the message names the one to decide first. If the lender saved a later
  payment, the waiting one cannot be approved: undo that payment or reject the collection. The reason
  of a rejection is shown to the employee; the reason of an undo is not. Approving is one by one: an
  "approve all of this employee" button is not built.
- 26 Dec 2026: Feature 5 committed by the owner (5a7e48a). Asked by the owner: the Home tile now says
  "Employee" (one line), and the Add / Edit employee page is redesigned like the borrower form: live
  card on top, sections, designation chips, feature rows with icons, Save always in sight, asks before
  leaving with unsaved changes. No backend change. App 475 (1 skipped), analyzer clean. Not yet seen
  on a phone.
- 26 Dec 2026: Owner's phone test found **the same due collected and approved twice**. Cause: waiting
  collections were checked against all that is left on the loan, so the second one was taken as an
  advance on the next EMI. Fixed on the server (rule 5, `ALREADY_COLLECTED`); the app offers only what is
  still due, hides Collect when all of it waits, and shows waiting money on the home and lists. Data
  already approved twice is not changed: the lender undoes the extra payment in the loan. After an
  approval the next EMI can be collected in advance, as before. Redesigned as asked: employee cards and
  sheet, login, reset password, turn off login and "Select how many" popups, the employee's home.
- 26 Dec 2026: The two changes above were committed by the owner (6a3fcb3). More than all that is
  left on the loan is refused as before; the owner agreed to keep this. An amount above what is due now (late +
  today) is allowed as an advance, but the employee is asked first ("More than what is due"), and the lender sees
  "₹X more than what is due now" on it in Approvals (`aboveDue`, worked out as the loan stands today, so it also
  shows when the lender took the same due meanwhile). Tests: part of an EMI with paise, the rest later, and more than
  the EMI. Not yet seen on a phone.
- 26 Dec 2026: **Feature 6 built.** Backend: `GET /reports/employees` (dates, one person or all),
  `tests/employee_collections.test.js` (4). App: Reports > Employees (total, each employee, the lender as
  "You"), one person's page with every payment (also from the employee's sheet: Collections), PDF and Excel
  of everybody or one person, and "Collection by employee" in Download reports; a "Today" choice in the
  report dates. `test/employee_collections_test.dart`. Counted by the day of collection. Received = saved on
  loans, so all rows together equal the collection report; waiting and rejected are shown apart and never
  added. Undone and cancelled ones are left out. An employee whose login is off is listed only when they have
  something in the dates. Not yet seen on a phone.
- 26 Dec 2026: Owner noticed that the "Add borrower" switch does nothing yet: it belongs to Feature 8, not
  built. Owner chose Feature 6 first.
- 26 Dec 2026: **Feature 7 built.** Owner: one section (31–60) to one employee, another (61–90) to another.
  Backend: `GET /employees/late-borrowers`, `tests/employee_risk.test.js` (3). App: "Assign by days late" (from
  Employees, and Reports > Risk: "Assign to employees"): sections with who has them now; everybody in a section
  is ticked, some can be left out; asks before moving from another employee. The employee's Overdue list has the
  same sections. `test/assign_by_late_test.dart` (5). A borrower with loans in two sections is in one only, that
  of their most late loan. Borrowers stay with the employee when their days late change (D6). Instead of an
  employee filter on the risk report (7.1), each section shows who has its borrowers. Backend 881, app 498
  (1 skipped), analyzer clean. Not yet seen on a phone.
- 26 Dec 2026: Owner said yes to D8 as recommended. **Feature 8 built.** Backend: `POST /staff/borrowers`,
  `borrowers.addedBy`; `tests/staff_add_borrower.test.js` (7). App: "Add borrower" on the employee's home when
  switched on, the lender's own form; "Added by" on the lender's borrower page (Collected by card and
  Activity); 5 tests in `test/staff_test.dart` and `test/borrower_manage_test.dart`. Aadhaar or PAN in use
  (live or deleted): refused, "ask your lender", never whose. Mobile in use: asks first, as families share
  one. An employee cannot correct what they saved: the lender edits it. The lender gets no alert for a new
  borrower. Backend 888, app 503 (1 skipped), analyzer clean. Not yet seen on a phone. All features are built.
- 26 Dec 2026: Asked by the owner before pushing: check that nothing old broke. The 825 backend tests from before
  the employee panel (90f1962), run unchanged on today's code: 823 pass; the other two only notice the additions
  (new routes, a new count on the dashboard). New `tests/employee_panel_flow.test.js` (2): all 8 features in one
  day; and money through an employee leaves the loan, its EMIs, dashboard, kamai and risk exactly as money taken by
  the lender. Fixed a Feature 8 test that did not really turn the login off. Backend tests now 890.
- 26 Dec 2026: Asked by the owner: Employees, Assign by days late and its section page (and Assign borrowers, to
  match) redesigned like the borrower form: navy header with a card, share bars, a colour per section, borrower
  cards to tick. Shared parts in `widgets/panel_widgets.dart`. Look only: no change to what is sent or to the
  backend. Two tests for a small phone with large letters. Not yet seen on a phone.
- 26 Dec 2026: Asked by the owner: an employee sees what was assigned to them in the format of the risk report and can
  download it. The employee's Overdue page now has the late total, "Late by days" (each section with borrowers,
  amount and share of the late money) and a PDF or Excel of all or of one section (`staff_overdue_page.dart`,
  `late_report.dart`). Columns: borrower, mobile, village, days late, late EMIs, late, penalty, due today, waiting.
  Never the balance, loan book or PAR %, as decided in D4. App only, no backend change. 5 tests in
  `test/staff_test.dart`. Not yet seen on a phone.
- 26 Dec 2026: Asked by the owner: assigning was unclear when a borrower already had an employee. A borrower's card
  now says "Assigned to Bina" or "Not assigned"; the employee sheet shows with whom the ticked borrowers are now,
  and "Already assigned to Suresh" (cannot be chosen when all are with them); the question before moving names each
  borrower and their employee (`moving_list.dart`). Borrowers already with the chosen employee are not sent again.
  App only. App 510 (1 skipped), analyzer clean. Not yet seen on a phone.
- 26 Dec 2026: Owner: back to the simple Overdue list for the employee until the client has decided. The risk format
  with PDF / Excel (entry before the last) is taken out of the code; a copy is kept outside the project in
  `StudioProjects/AKFinance_saved_overdue_risk_screen/`. The assign screens are unchanged.
- 26 Dec 2026: The client asked for Download reports in the employee's app, looking as the lender's does, without
  Collection, Profit, Interest and the like. **Feature 9 built** (`staff_report.service.js`, `ReportPdfPage.staff`).
  Left out as well: Collection by employee, Loans given and Portfolio at Risk (the whole book). Because of D4 the
  Balance column is not there and dates stop at the end of this month; the dealer ("Assigned to") is not shown.
  Money waiting for approval is not counted as paid, as in the lender's report. Home tiles no longer overflow with
  large letters. Backend 901, app 512 (1 skipped), analyzer clean. Not yet seen on a phone. Backend goes live first.
- 26 Dec 2026: Asked by the owner: every feature tested one by one, and the tests from before the employee panel (90f1962)
  run on today's code. Now: backend 902, app 512 (1 skipped), analyzer clean. Old backend tests: 823 of 825; the two
  notice only additions (routes, dashboard count). Old app tests, with the two fakes updated: 421 of 429; six tap a
  place that moved because of new buttons, two have no data for the new report. No old feature broken. Also a test
  that borrowers assigned from Risk are in that employee's reports with the same days and amounts.
- 26 Dec 2026: Owner: Reports, Employees, PDF stayed on "Making…" for over a minute. Not reproduced: the PDF itself takes
  under a second and the live server answered in 0.5 s. The screen could wait two minutes for a silent server, and as
  long as the share sheet did not answer. Now: one person's file is made from the payments on the screen, 30 s at most
  for the server then a message, and the button is free once the file is made. Reports over 20 pages no longer fail in
  debug builds.
