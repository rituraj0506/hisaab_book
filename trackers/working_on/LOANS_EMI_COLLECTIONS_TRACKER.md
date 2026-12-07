# Loans v2: EMI, One-time, Byaj, Penalty, Collections — tracker

Status: **Step 11 (Reports as PDF) built and tested — all 11 steps built; waiting for owner check on the phone. Open: P11 / P12 client answers, Aadhaar/PAN encryption, deploy**
Reference: FreeBird app screen recording (3 Dec 2026) + client's Expected Repayments PDF.
Rule: we copy the *flow*, not the look. Our UI stays our own (navy/blue HisabBook style).

---

## 1. Ask (5W + H)

| | |
|---|---|
| **What** | Full loan life cycle: create a loan (EMI / One-time / Byaj), see its repayment schedule, collect payments, add and waive penalties, close or settle early, and see what is due today / overdue / coming up. |
| **Why** | The client works like FreeBird: daily/weekly/monthly kishte, charges cut at payout, late fees. The current app only has a basic byaj loan and mock screens. |
| **Where** | Backend `backend/hisabbook_backend/src/modules/{loans,payments,transactions}`; Flutter `lib/features/{loans,collections,dashboard}`. |
| **When** | Starts after owner approves section 6. One step at a time (section 7), each step approved before the next. |
| **Who** | Lender (owner) uses the app. Borrowers never log in. Owner approves every step. |
| **How (done =)** | Every step: backend first with tests, then the Flutter screen with tests, then the owner checks it on the phone. Money maths never off by a paisa. |

---

## 2. Scope

### In (we build)
- 3 loan types: **EMI**, **One-time**, **Byaj** (section 3).
- Interest: **Flat** and **Reducing** (EMI loans); rate as % per month / year / week, or % on the loan amount, or a fixed ₹ interest amount.
- EMI frequency: **daily** (with chosen weekdays, e.g. skip Sunday), **weekly**, **monthly**.
- Charges at payout: processing fee, insurance, document charges (₹ or %); cut from payout or collected separately. Option to collect full interest upfront (flat only).
- Penalty: rule set on each loan + manual add / change / waive at any time, with a reason.
- Payments: full, partial, advance, early close with discount, undo of a wrong entry.
- Collections: due today, overdue, coming up; quick Collect.
- Dashboard numbers from real data, including **Kamai (revenue / profit)** by month and year (section 3.9).
- **Portfolio at Risk (PAR)**: how much of the loan book is overdue, by days (section 3.10).
- Reports (last phase): Expected Repayments, Collection, Lent/Disbursement, Overdue (Arrears), PAR, Kamai — PDF and Excel (both built 5 Dec 2026).

### Out (FreeBird has it, client does not need it now)
Take a Loan, Bank Loan, staff / agents and "Assign to", tags, mobile lock, auto-debit (recurring payments), guarantor, collateral and attachments, agent-wise report, strike rate, write-off / recovery and bad loans. Can be added later without changing the loan maths.

---

## 3. How each loan type works (with worked examples)

All money is stored in **paise** (whole numbers) so there is never a rounding drift.
All dates are India dates (no time part). A month is counted as **30 days**, a year as **360**, a week as **7** (same rule the current backend uses).

### 3.1 EMI loan, Flat interest
Interest is worked out once, on the full loan amount, and split equally across all kishte.

> ₹1,00,000, **18% on the loan amount**, 12 monthly kishte, given 3 Dec 2026
> - Interest = 1,00,000 × 18% = **₹18,000**; total to pay = ₹1,18,000
> - EMI = 1,18,000 ÷ 12 = 9,833.333… → **₹9,833.33**
> - Kishte 1–11 = ₹9,833.33; **kisht 12 = ₹9,833.37** (the last kisht takes the leftover paise, so the total is exactly ₹1,18,000)
> - Inside each kisht: principal ₹8,333.33 + interest ₹1,500.00 (last: ₹8,333.37 + ₹1,500.00)
> - First kisht 3 Jan 2027, last kisht 3 Dec 2027

If the rate is **per month / year / week** instead of "on the loan amount", interest = loan × rate × (loan length in days ÷ days in that period). Loan length = from the given date to the last kisht date, counted like this:
- **Monthly kishte and one-time loans:** whole calendar months × 30 + leftover days. So 12 monthly kishte = 360 days and "2% a month" is exactly 24% (₹24,000), even though 3 Dec 2026 → 3 Dec 2027 is 365 calendar days.
- **Daily and weekly kishte:** real calendar days (P1).

> ₹10,000, 3% per month, 60 daily kishte every day, given 1 Jan
> - Length 60 days = 2 months → interest = 10,000 × 3% × 2 = ₹600; total ₹10,600
> - EMI = ₹176.67 for kishte 1–59, **₹176.47** for kisht 60

### 3.2 EMI loan, Reducing interest (bank style)
Interest each kisht is on the principal still left, so EMI stays the same but the interest part falls each time.

> ₹1,00,000, 2% per month, 12 monthly kishte
> - EMI = P × i × (1+i)ⁿ ÷ ((1+i)ⁿ − 1) with i = 2%, n = 12 → **₹9,455.96**
> - Kisht 1: interest 2,000.00, principal 7,455.96; kisht 2: interest 1,850.88 …
> - Total interest ₹13,471.53, total ₹1,13,471.53; last kisht ₹9,455.97 (adjusted so principal ends at exactly ₹0)
> - For weekly / daily kishte the rate per kisht is the monthly rate × 7/30 or × 1/30.

### 3.3 One-time loan
Borrower pays everything back on one due date.

> ₹50,000, 2% per month, given 3 Dec 2026, due 3 Mar 2027 (90 days)
> - Interest = 50,000 × 2% × 90/30 = ₹3,000 → **₹53,000 due on 3 Mar 2027**
> - Part payments before the due date are allowed.

### 3.4 Byaj loan (what the app has today)
No fixed end. Interest runs day-wise on the principal still left; byaj is due every month on the loan date; principal can be returned any time, in parts.

> ₹50,000 at 2% per month → byaj ₹1,000 a month (₹500 for 15 days).
> Borrower returns ₹20,000 principal → byaj from that day is on ₹30,000 = ₹600 a month.

### 3.5 Charges at payout
> ₹1,00,000 loan, processing fee 2.5% (= ₹2,500), payout type "cut from payout"
> - Borrower gets **₹97,500** in hand; still repays on ₹1,00,000.
> - "Collect separately" instead: borrower gets ₹1,00,000 and the ₹2,500 shows as a pending charge.
> - "Collect full interest upfront" (flat only): ₹18,000 is cut from payout too, kishte are principal only.

### 3.6 Penalty
Set on the **Repayment step** when the loan is made ("Penalty for overdue"), like FreeBird:
the lender types a **₹ amount per missed kisht**. The % box next to it is only a helper
(% of the loan amount, as in FreeBird: 0.59% of ₹1,00,000 = ₹590); the ₹ amount is what is saved.
Optional **grace days** (default 0). Penalty 0 = no penalty.

A kisht gets the penalty **once**, when it is still not fully paid after its due date + grace days.
It is added on top of that kisht.

> Kisht ₹1,000 due 3 Jan, penalty ₹20, grace 0
> - Not paid (or only part paid) by 3 Jan → from 4 Jan that kisht shows **₹1,020**
> - Missed again in February → February's kisht also gets its own ₹20 (once per kisht, never per day)
>
> EMI ₹9,833.33 due 3 Jan, grace 3 days, penalty ₹500
> - 2 Jan: borrower pays ₹5,000 → kisht still short
> - 7 Jan (grace ended 6 Jan): **₹500 penalty added** to that kisht
>
> At collection time the lender can still add extra penalty, change it, or waive all/part of it —
> reason is required and it shows in history.

### 3.7 Where a payment goes
Oldest unpaid kisht first. Inside a kisht: **penalty → interest → principal**. Anything left over moves to the next kisht.

> Kisht above (interest 1,500, principal 8,333.33):
> - ₹5,000 on 2 Jan → interest 1,500, principal 3,500 (kisht left: 4,833.33)
> - ₹500 penalty added on 7 Jan
> - ₹6,000 on 10 Jan → penalty 500, principal 4,833.33 → kisht **paid**; ₹666.67 goes to kisht 2 (its interest first)

### 3.8 Kisht status
`upcoming` → `due` (on the date) → `overdue` (after the date, not fully paid) → `partly paid` / `paid`.
A loan is **closed** when every kisht and every penalty is paid (or waived).

### 3.9 Kamai (revenue / profit)
**Principal is never kamai** — it is the lender's own money coming back. Kamai is only:
interest collected + charges/fees collected + penalty collected. Counted in the month the money
actually comes in (cash basis). Waived interest or penalty is not kamai.

| When | Entry | Kamai that month |
|---|---|---|
| 3 Dec 2026 | Loan A given, processing fee ₹2,500 cut from payout | **₹2,500** (Dec) |
| 3 Jan 2027 | Kisht ₹9,833.33 paid = interest 1,500 + principal 8,333.33 | **₹1,500** (Jan) |
| 10 Jan 2027 | Penalty ₹500 paid | **+₹500** (Jan total ₹2,000) |
| Whole loan, all paid | 18,000 interest + 2,500 fee + penalties | ₹20,500 + penalties |

Two numbers per month, like FreeBird's Business screen:
- **Kamai (asli)** = what was collected in that month (dark bar).
- **Expected kamai** = collected + interest/charges of kishte due in that month and still unpaid
  (light bar, current month only, marked "~").

> January: 3 loans have kishte due with interest 1,500 + 2,000 + 600 = ₹4,100.
> Two of them paid (1,500 + 600) → **Kamai ₹2,100**, **Expected ₹4,100**.

Byaj loans: byaj collected is kamai. Upfront interest: kamai on the loan date (it was collected then).
Reducing loans: the interest part of each kisht from the schedule.

### 3.10 Portfolio at Risk (PAR)
Shows how much of the money out in the market is stuck. Checked against FreeBird's PAR screen
(their numbers: book ₹36,73,508.58, PAR 1+ 52.8%, 30+ 26.1%, 90+ 10.1% — same formula).

- **Loan book** = balance of every open loan added up.
- **Days overdue** of a loan = days from its **oldest unpaid kisht's due date** to today.
- **PAR N+** = balance of loans overdue more than N days ÷ loan book × 100.
- The **whole balance** of a late loan counts as at risk, not just the late kisht.
- **Ageing buckets**: Not overdue, 1–30, 31–60, 61–90, 91–180, 180+ days — loans, overdue amount, balance.

> Loan book ₹10,00,000 in 4 loans:
> L1 ₹4,00,000 not late · L2 ₹3,00,000 late 10 days · L3 ₹2,00,000 late 45 days · L4 ₹1,00,000 late 100 days
> - PAR 1+ = (3 + 2 + 1) ÷ 10 = **60%**
> - PAR 30+ = (2 + 1) ÷ 10 = **30%**
> - PAR 90+ = 1 ÷ 10 = **10%**

Byaj loan: late when a month's byaj is unpaid. One-time loan: late after its due date.

---

## 4. Edge cases we must handle (each gets a test)

**Creating**
1. Amount 0, negative, more than 2 decimals, above ₹10 crore → rejected.
2. Rate 0% is allowed (interest-free loan); interest switch off = 0%.
3. 1 kisht only; 365 daily kishte; 520 weekly kishte (upper limits).
4. Daily with no weekday chosen → rejected; all weekdays off except one → works.
5. Monthly on 29/30/31: given 31 Jan → kishte on 28 Feb (29 in a leap year), 31 Mar, 30 Apr… (last day of a short month, never skips a month).
6. Given date in the future → rejected; very old date (back entry) → allowed, past kishte show as overdue at once.
7. First kisht date before the given date → rejected.
8. Charges more than the loan amount → rejected; payout can never go below ₹0.
9. Total that does not split evenly (paise) → last kisht adjusts, total exact.
   Every kisht must be at least 1 paisa: a loan too small for its kisht count (e.g. ₹0.50 in 51 kishte) is rejected.
10. Reducing with rate 0 → EMI = amount ÷ n (formula would divide by zero).
11. Borrower deleted/archived or another owner's borrower → 404.
12. Double tap on Save → only one loan (idempotency key).
13. Loan number already used → next free number; the lender can type their own but duplicates are rejected.

**Collecting**
14. Payment 0 or negative → rejected; more than the total still due → rejected (no silent extra).
15. Payment exactly clears the loan → loan closes.
16. Advance payment (before due) → goes to the next kishte; they show as paid in advance.
17. Payment dated before the loan date or in the future → rejected.
18. Back-dated payment entered after a penalty was added → penalty stays unless the lender waives it (proposal P6).
19. Two payments at the same moment (two phones) → both saved correctly, no lost update (database transaction).
20. Undo a wrong payment → balances go back exactly; history keeps both entries.

**Penalty**
21. Paid on the last grace day → no penalty.
22. Waive more than the penalty → rejected.
23. Penalty ₹0 → never added automatically; manual add still works.
24. Loan closed → no new penalties.

**Closing / editing**
25. Early close with discount → discount recorded as a separate "interest waived" entry, not hidden.
26. Any edit or delete of a saved loan → blocked by the API (P8), with or without payments.
    A loan entered by mistake: **Cancel** (only before its first payment) — it stays in history as
    "Cancelled", is left out of every total, and a new correct loan is made.
27. Borrower with an active loan cannot be deleted (already built).

**Kamai and PAR**
28. Payment split across months (part in Jan, rest in Feb) → interest part counted in the month each part came in.
29. Undo of a payment → its kamai is removed from that month too.
30. Cancelled loans → not in kamai, loan book or PAR.
31. Loan book 0 (no open loans) → PAR shows 0%, no divide-by-zero.
32. Kisht due today and unpaid → not overdue yet (0 days); tomorrow → 1 day (PAR 1+).
33. Partly paid old kisht → loan still late from that kisht's date.
34. All numbers per lender only; another lender's loans never counted.

---

## 5. Data (backend)

- **Loan**: type, amount, rate rule, interest type, frequency + weekdays, kisht count, dates, charges, payout, penalty rule, status, loan number (`Loan-1`, `Loan-2` … per owner).
- **Installments** (the schedule): saved when the loan is made, so later code changes never silently change an old loan. Each kisht keeps due date, principal, interest, penalty, and how much of each is paid.
- **Transactions** (ledger): payout, charge, payment, penalty added, penalty waived, interest waived, undo. Nothing is ever edited in place; corrections are new entries.
- Existing dev loans are treated as **Byaj** loans (no data loss).

---

## 6. Proposals — all decided 3 Dec 2026 (owner approved the **bold** answers; P2 and P8 set by owner)

| # | Question | Decision |
|---|---|---|
| P1 | Interest for per-month/week/year rates on daily kishte that skip days: count calendar days to the last kisht, or count only kisht days? | **Calendar days** (money is out for that long) |
| P2 | How is penalty set? | **Owner: ₹ amount per missed kisht, set on the Repayment step (% box only a helper, of the loan amount like FreeBird); added once per missed kisht.** See 3.6 |
| P3 | Byaj loans: penalty when monthly byaj is not paid? | **Yes, same rule + grace days** |
| P4 | One-time loan after the due date: does interest keep running? | **No — amount is fixed; only penalty applies.** Lender can add more manually. |
| P5 | Extra money paid in advance | **Goes to the next kishte** (no change in EMI). Separate "close early" button for settling everything. |
| P6 | A payment dated inside the grace period but entered later | **Penalty is removed automatically** if the back-dated payment cleared the kisht in time |
| P7 | Early close of a flat loan | **Lender types a discount on the remaining interest** (0 by default) |
| P8 | Edit / delete a loan | **Owner: never — a saved loan cannot be edited or deleted.** Wrong entry → Cancel before the first payment and make a new one (edge case 26). |
| P9 | Undo payment | **Only the latest payment of a loan, within 7 days**, with a reason |
| P10 | Loan number format | **`Loan-1`, `Loan-2` …** auto, editable, unique per lender |
| P11 | **Open** — Loan "balance" for PAR and loan book: what the borrower still owes (principal + interest, like FreeBird) or only principal left? | **What the borrower owes** (matches FreeBird, easy for the client to compare) |
| P12 | **Open** — Kamai counted when collected (cash) or when due? | **When collected**; "expected" shown separately |
| P13 | Charge "collected separately": how is it collected? | **Owner (4 Dec 2026): taken first from the next payment(s)**, before any kisht |

---

## 7. Step-wise plan (each step: backend → tests → Flutter → tests → owner checks on phone → approve)

| Step | What | Backend | Flutter | Status |
|---|---|---|---|---|
| 0 | Approve sections 3, 4, 6 | – | – | [x] 3 Dec 2026 |
| 1 | **Loan maths engine** — schedule for EMI flat/reducing, all frequencies, weekdays, month-end dates, rounding; one-time; byaj; charges/payout | `src/modules/loans/engine/` + `tests/loan_engine.test.js` (90 tests) | – | [x] built 3 Dec 2026, owner review pending |
| 2 | **Create loan** — 4-step form (Loan → Interest → Charges → Repayment), live schedule preview, review, save | `POST /loans/preview`, `POST /loans`, `GET /loans/next-number` (`tests/loan_create.test.js`, 53 tests) | Give loan wizard + review (`test/loan_create_test.dart`, 28 tests) | [x] built 4 Dec 2026, owner phone check pending |
| 3 | **Loans list + loan detail** — progress, kisht chips, schedule (history moves to step 4 with the ledger) | kisht `status`, `percentRepaid`, `overdueCount/Amount`, `daysOverdue`, `nextDue` on every loan; `GET /loans?search=`; `GET /loans/counts` (`tests/loan_view.test.js`, 16 tests) | Loans tab (Active/Closed, search, paging), loan detail, kisht sheet, loans on borrower profile; Logout moved to Home → Account (`test/loan_view_test.dart`, 21 tests) | [x] built 4 Dec 2026, owner phone check pending |
| 4 | **Collect payment** — allocation, ledger, undo | `POST /loans/:id/payments` (+ `/preview`), `/payments/:pid/undo`, `GET /loans/:id/transactions`; DB transactions (`tests/payment.test.js` 33, `tests/payment_allocation.test.js` 18) | Collect sheet with live split, History card with Undo (`test/loan_payment_test.dart`, 12) | [x] built 4 Dec 2026, owner phone check pending |
| 5 | **Penalty** — automatic rule + manual add / waive | worked out from dates (`engine/penalty.js`, `loan.penalty.js`); `POST /loans/:id/penalties` (`tests/penalty.test.js`, 24) | Kisht sheet breakup + Add / Waive, byaj card penalty, history entries (`test/loan_penalty_test.dart`, 6) | [x] built 4 Dec 2026, owner phone check pending |
| 6 | **Settle early, cancel wrong entry** | `GET /settlement`, `POST /settle` (discount on interest left), `POST /cancel` (`tests/settle_cancel.test.js`, 15) | ⋮ menu on a loan: Settle sheet, Cancel dialog; Cancelled tab (`test/loan_settle_cancel_test.dart`, 7) | [x] built 4 Dec 2026, owner phone check pending |
| 7 | **Collections** — due today / overdue / coming up | `GET /collections?view=today\|overdue\|upcoming&days=&search=` with summary + collected today (`tests/collections.test.js`, 15) | Collections page (Today / Late / Next N days tiles, search, Collect with amount filled in); Home tiles open it (`test/collections_test.dart`, 10) | [x] built 4 Dec 2026, owner phone check pending |
| 8 | **Dashboard on real data** — loan book, active loans, borrowers, due today, overdue | `GET /dashboard`: loan book (principal + interest etc.), open loans, borrowers, due today / late / next 7 days, collected today and this month, given this month, latest 5 loans (`tests/dashboard.test.js`, 9) | Home banner, tile badges, Collections strip, This month cards, Recent loans that open the loan (`test/dashboard_test.dart`, 8) | [x] built 4 Dec 2026, owner phone check pending |
| 9 | **Kamai (revenue / profit)** — month and year bars, current month expected (light bar), tap a bar for breakup (interest / charges / penalty) | `GET /reports/kamai?period=month\|year&year=` (`tests/kamai.test.js`, 11) | Reports tab: Monthly / Yearly, year switch, total + split, bar chart (collected dark, expected light), breakup sheet; sample report data removed (`test/kamai_test.dart`, 7) | [x] built 4 Dec 2026, owner phone check pending |
| 10 | **Portfolio at Risk** — PAR 1+/30+/90+, ageing buckets, list of late loans | `GET /reports/par?bucket=&search=` (`tests/par.test.js`, 8) | Reports tab → Risk (PAR): book, PAR tiles, buckets (tap to list), search, late loans that open the loan (`test/par_test.dart`, 7) | [x] built 4 Dec 2026, owner phone check pending |
| 11 | **Reports as PDF** — Expected Repayments, Collection, Lent, Overdue, PAR, Kamai | `GET /reports/statement?type=expected\|collection\|lent\|overdue&from=&to=` (+ PAR, Kamai endpoints) (`tests/statement.test.js`, 7) | Report PDFs page (Home → PDF Reports, Reports tab → PDF): choose report and time, PDF made on the phone (pdf package, Roboto with ₹), shared with `printing` (`test/report_pdf_test.dart`, 17) | [x] built 5 Dec 2026, owner phone check pending |

Before step 4: MongoDB transactions need a replica set; Atlas has it, tests will run mongodb-memory-server in replica-set mode.

---

## 8. Risks

- **Money maths** is the core risk → step 1 is maths only, with hand-worked examples from section 3 as tests, before any screen.
- Changing the loan model breaks the current `/loans` API and Flutter mock screens → old data mapped to Byaj; Flutter loans stay on mock until step 3 is ready.
- Penalty on read vs stored: penalties are worked out when a loan is read and saved when money moves, so no night job is needed; a job can be added later for reports.
- FreeBird bug seen in the video: review said "Est. to close 03 Dec 2027 (10 months, 29 days)" for a 12-month loan. Our "closes in" text is tested.
- Aadhaar/PAN plain-text risk still open (see the borrowers tracker).

## 9. Decisions

| Date | Who | Decision |
|---|---|---|
| 3 Dec 2026 | owner | Build like FreeBird's flow, our own UI; drop features the client does not need (section 2) |
| 3 Dec 2026 | owner | Loan types: EMI + One-time + Byaj |
| 3 Dec 2026 | owner | Interest: Flat + Reducing, chosen per loan |
| 3 Dec 2026 | owner | Penalty: rule per loan (fixed ₹ or %, grace days) + manual add/change/waive |
| 3 Dec 2026 | owner | Payment order: penalty → interest → principal, oldest kisht first |
| 3 Dec 2026 | owner | Work order: one feature at a time, backend first, then Flutter, each with tests and owner approval |
| 3 Dec 2026 | owner | P2: penalty = ₹ per missed kisht, set on the Repayment step, added once per kisht (e.g. ₹1,000 + ₹20 = ₹1,020) |
| 3 Dec 2026 | owner | P8: a saved loan is never edited or deleted |
| 3 Dec 2026 | owner | P1, P3–P7, P9, P10 approved as recommended |
| 3 Dec 2026 | Claude | Because of P8, a wrong entry is fixed by Cancel (before first payment only, kept in history) + a new loan |
| 3 Dec 2026 | Claude | Interest length: monthly/one-time count calendar months (×30) + days; daily/weekly count calendar days — keeps the client PDF numbers exact (section 3.1) |
| 3 Dec 2026 | Claude | Limits: up to 365 daily, 520 weekly, 240 monthly kishte; rate up to 100% per period; loan up to ₹10 crore |
| 4 Dec 2026 | Claude | Every number on the form comes from `POST /loans/preview` (same code as save), so the review shows exactly what gets saved; the app does no loan maths of its own |
| 4 Dec 2026 | Claude | Double tap / retry safety: the form sends one `Idempotency-Key`; the same key again returns the first loan (200), never a second one |
| 4 Dec 2026 | Claude | Loan numbers from a per-lender counter (`Loan-1`, `Loan-2` …); a hand-typed number already used → 409 `LOAN_NUMBER_TAKEN`; auto numbers skip hand-typed ones |
| 4 Dec 2026 | Claude | Old-style byaj request (no `kind`) still accepted, so nothing that used the first API breaks; old `LN-XXXXXX` numbers stay as they are |
| 4 Dec 2026 | owner | Bottom bar: Home, Borrowers, (+), Loans, Reports; Logout moved to Home header → Account |
| 4 Dec 2026 | Claude | "Days late" counts from the oldest late kisht (or byaj month); "% repaid" rounds down so 100% only shows when nothing is left |
| 4 Dec 2026 | Claude | Byaj month is late when its due date has passed and byaj is not paid up to that date |
| 4 Dec 2026 | owner | Payment records mode (Cash / UPI / Bank / Other, default Cash) + optional note |
| 4 Dec 2026 | owner | P13: pending charges are taken first from payments |
| 4 Dec 2026 | owner | Byaj payment: charges → penalty → byaj up to the payment date → principal (automatic) |
| 4 Dec 2026 | Claude | A payment cannot be dated before the last payment (byaj is worked out in date order); not before the loan date, not in the future |
| 4 Dec 2026 | Claude | Byaj owed = byaj counted through every principal change − all byaj paid; a part-paid month stays late (fixes the earlier "paid till" shortcut) |
| 4 Dec 2026 | Claude | Loan update + ledger entry are one MongoDB transaction; payments on the same loan at the same moment are retried, never lost |
| 4 Dec 2026 | Claude | Automatic penalty is never stored: worked out from due date + grace and the day the kisht's principal + interest were cleared. So it is added once, P6 (back-dated payment in time) and undo work by themselves, no night job. Only the lender's adds / waives are stored, with a reason, in the ledger |
| 4 Dec 2026 | Claude | A kisht is "paid in time" when principal + interest are cleared by due date + grace; an unpaid penalty keeps the kisht open (status late) until paid or waived |
| 4 Dec 2026 | Claude | "Change penalty" = add more or waive part; waiving more than is left → refused. Penalty changes are not undone; waive reverses an add |
| 4 Dec 2026 | Claude | Settle early (P7): discount only on interest still left (not principal, penalty or charges), taken from the last kishte first; settlement = one payment that closes the loan; undoing it brings the discount back |
| 5 Dec 2026 | Claude | Report PDFs are made on the phone (packages `pdf` + `printing`), not on the server: no server load, works with the same data the screens use. Font Roboto (Apache 2.0) is bundled because the PDF default font has no ₹ sign. Expected / Collection / Lent take a from–to time (at most one year); Overdue and PAR are as of today; Kamai by year or all years. Collection PDF is landscape (10 columns). Names in Hindi script are not supported in PDFs (owner: not needed) |
| 6 Dec 2026 | owner | **Replaces the penalty part of P1 (3 Dec):** a kisht payment no longer pays penalty first; penalty is paid on its own (any part); loan stays open until penalty is paid or waived. Details: `CLIENT_REQ_PENALTY_REPORTS_RECEIPTS_TRACKER.md` |
| 5 Dec 2026 | owner | On screens and in report files the word is **Profit**, not Kamai (Reports tab, breakup sheet, PDF / Excel title, sheet and file name `hisabbook_profit_…`). Code and API names stay `kamai` (nothing a user sees) |
| 5 Dec 2026 | owner | Aadhaar / PAN encryption: not now (stays plain text, masked on screens and in history; risk noted in section 8) |
| 5 Dec 2026 | owner | Collect sheet: the Collect button is pinned at the bottom (form scrolls above it). Login: "Your data is encrypted and backed up" removed until encryption and backups really exist |
| 5 Dec 2026 | owner | Collections list pages (30 loans a page) and Excel export of all six reports |
| 5 Dec 2026 | Claude | Paging uses a cursor (where the last loan stood in the order, with the loan id as tie-break), not page numbers: a loan paid between pages never makes another one repeat or vanish. A failed next page shows "Try again" and never retries by itself. Excel files (.xlsx) are written by our own small writer (the `excel` package cannot sit next to `pdf`: different `xml` versions); PDF and Excel come from the same tables, so they always show the same columns and numbers. Money, counts, % and dates are real Excel numbers (can be added up); mobile numbers stay text |
| 5 Dec 2026 | owner | The server also refuses new Byaj and Reducing loans (preview and save), not only the app form: 400 `LOAN_TYPE_NOT_OFFERED` / `INTEREST_TYPE_NOT_OFFERED`. Saved loans are not touched. Setting `ALLOW_OLD_LOAN_TYPES` (default false) turns them back on; tests run with it on so the old-loan maths stays covered |
| 5 Dec 2026 | owner | Home: Byaj Calculator tile and Notifications icon removed for now. Hindi-script names in PDFs: not needed |
| 5 Dec 2026 | owner | Give loan form: only **EMI** and **One-time** (Byaj removed — it confused people) and interest only **Flat** (Reducing / bank style removed). Old byaj / reducing loans still open, collect, settle and report as before; the backend still understands them |
| 4 Dec 2026 | Claude | PAR follows the recommended P11 (balance = everything the borrower still owes: principal + interest + penalty + pending charges) until the client answers. PAR N+ = loans **N or more** days late (so 1 day late is PAR 1+, edge 32). % has one decimal; book 0 → 0%. Buckets and the list come from the same rows as Collections and Home |
| 4 Dec 2026 | Claude | Kamai follows the recommended P12 (when collected) until the client answers. Sources: payments not undone (interest/byaj, charges, penalty parts, by payment date) + at the loan date the charges cut from payout and upfront interest. Cancelled loans and settle discounts are never kamai. "Expected" (current month only) = kamai so far + interest/byaj of kishte due this month still unpaid (penalty and arrears from earlier months not included) |
| 4 Dec 2026 | Claude | Home: loan book = everything still owed on open loans (principal left + interest / byaj still to come + penalty + pending charges). "Given this month" = money handed over (payout after charges cut), cancelled loans left out. "Collected" = payments not undone, settle payments included. Same maths as loan and Collections screens. Home no longer uses sample data |
| 4 Dec 2026 | Claude | Collections: one row per open loan. Late = same late amount as the loan screen (penalty included); Today = kisht / byaj due today; Coming up = tomorrow to N days (3/7/15/30, default 7). "Collect now" = pending charges + late + today, typed in for the lender. Summary is not narrowed by search. No paging (one lender's open loans fit in one call); revisit if a lender has thousands |
| 4 Dec 2026 | Claude | Cancel (P8): only while no payment stands (undone ones do not count); status `cancelled`, owes nothing, out of all totals and counts, kept in history with the reason; cannot be undone |

## 10. Log
- 3 Dec 2026: FreeBird recording reviewed (loan form, collections, reports); tracker written; 4 core decisions taken.
- 3 Dec 2026: section 6 decided (P2, P8 by owner; rest approved). Plan approved; Step 1 next.
- 3 Dec 2026: client explainer PDF made (`docs/client/Loan_Hisaab_Samjhein.pdf`).
- 3 Dec 2026: FreeBird Business (profit) and PAR screens reviewed; PAR formula checked against their numbers. Added 3.9 Kamai, 3.10 PAR, edge cases 28–34, P11–P13 (open), steps 9–11.
- 3 Dec 2026: **Step 1 done.** Engine in `backend/hisabbook_backend/src/modules/loans/engine/`
  (money, dates, schedule, charges, byaj). 90 new tests incl. every PDF example and an
  all-combinations "no paisa lost" check (5 amounts × 12 frequency/count × 7 interest setups).
  Old byaj formula now comes from the engine. Full backend suite: 205 passed, 7 todo.
- 4 Dec 2026: **Step 2 built.**
  - Backend: loan model holds kind, interest terms, saved kisht schedule, charges, payout, penalty
    rule; `POST /loans/preview`, `POST /loans` (Idempotency-Key), `GET /loans/next-number`; no edit/delete
    routes (P8, tested). Borrower totals include EMI loans. README updated. 53 new tests → 258 passed, 7 todo.
  - Flutter: Give loan form (Loan → Interest → Charges → Repayment → Review → Save) with live
    numbers, borrower picker (+ add new), ₹/% charges, penalty with % helper, warning for "% per month",
    "cannot be edited or deleted" note on review. Opens from Home +, borrower profile, and the
    "GIVE LOAN" snackbar. 28 new tests → 83 passed; `flutter analyze` clean.
  - Bug found by the widget test and fixed: switching an empty charge to % did nothing.
  - Screens checked as rendered images (real fonts); fixed double ₹/% signs, missing suggested loan
    number, and a hint pointing at a later step.
  - Loans list and loan details in the app still show sample data until Step 3.
- 4 Dec 2026: **Step 3 built.**
  - Backend: every loan now says where it stands today (kisht status upcoming/due/overdue/paid,
    % repaid, kishte late, amount late, days late, next due); byaj loans count late months.
    List search by borrower name / mobile / loan number (regex-safe, per lender), `/loans/counts`.
    16 new tests (dates relative to today so they never go stale) → 274 passed, 7 todo.
  - Flutter: Loans tab with Active/Closed counts, search, paging, empty and no-match screens;
    loan detail (amount to collect, % repaid, late banner, kisht date chips, kishte list, loan
    terms); kisht sheet (principal / interest / penalty / paid, "late by N days"); loans list
    on the borrower profile. 21 new tests → 104 passed; analyze clean.
  - Screens checked as rendered images; fixed avatar initials for names with brackets
    ("Ashish (Shamli)" showed "A(") everywhere in the app, and "late by" never below 1 day.
  - "Collect payment" on the Home grid and its screen are still sample data until Step 4.
- 4 Dec 2026: **Step 4 built.**
  - Backend: engine `allocation.js` (split, undo, byaj) and byaj ledger maths; `transactions`
    collection (disbursal / payment / payment_reversal, never edited); payment preview, collect
    (Idempotency-Key), undo (latest only, 7 days, reason), ledger list; loan closes when fully paid,
    closed loan refuses payments. Tests run on an in-memory replica set. 51 new tests → 325 passed,
    0 todo (the old payment todo list is now real tests).
  - Flutter: Collect sheet (quick amounts Late / Next / Full, date, mode, note, live split, "clears
    the whole loan"), History card with Undo + reason, loan page refreshes after payment / undo.
    Old sample "Record payment" screen, its cubit and the old byaj-only loan model removed; Home
    grid "Collect Payment" now opens the Loans tab. 12 new tests → 114 passed; analyze clean.
  - Penalties are still 0 until Step 5 (the split already handles them).
- 4 Dec 2026: **Step 5 built.**
  - Backend: `engine/penalty.js` (kisht and byaj-month rules), `loan.penalty.js` shared by loans and
    payments; kishte keep `clearedOn`; byaj loans keep a byaj-paid log and penalty paid / added /
    waived. Penalty is in totals, late amount, payment split (first), undo. `POST /penalties`
    (add / waive, reason, ledger entry). 24 new tests → 349 passed.
  - Flutter: kisht sheet shows penalty (late / added / waived) with Add / Waive dialogs (reason
    needed, waive limited to what is left); byaj card shows penalty with the same buttons; history
    shows penalty entries. 6 new tests → 120 passed (run twice; slow-machine timing in cubit tests
    made safer).
- 4 Dec 2026: **Step 6 built.**
  - Backend: loan status `cancelled`; kisht `interestWaivedPaise` / byaj `byajInterestWaivedPaise`;
    engine `allocateDiscount` / `applyDiscount`; settlement quote, settle (Idempotency-Key, undo-able),
    cancel (ledger `loan_cancelled`). Counts now `{ active, closed, cancelled }`. 15 new tests → 364 passed.
  - Flutter: ⋮ menu on an active loan → Settle loan early (quote, "No discount" / "All interest",
    limit check, "Collect ₹X and close loan") and Cancel loan (reason, clear refusal if it has
    payments); cancelled loans show "Cancelled · reason", no Collect; Loans tab gets a Cancelled tab
    when needed (found and fixed: three tabs overflowed on narrow phones). 7 new tests → 127 passed.
- 4 Dec 2026: **Step 7 built.**
  - Backend: `collections` module, `GET /collections` (view, days 1–31, search); amounts from the same maths as the loan screen; collected today from the ledger (undone payments left out); closed / cancelled / other lenders never counted. 15 new tests → 379 passed.
  - Flutter: Collections page (collected today line, Today / Late / Next N days tiles with ₹ and loan count, day chips, search, cards with late / due today / charges, Collect opens the sheet with the amount typed in, list reloads after). Home tiles Collect Payment / Due This Week / Overdue open it. Found and fixed: card text overflow on narrow screens. 10 new tests → 137 passed.
- 4 Dec 2026: **Step 8 built.**
  - Backend: `GET /dashboard` (old path `/dashboard/summary` also answers) built on the collections rows and the ledger; collections service split into shared parts (open loan rows, view totals, ledger totals). 9 new tests → 388 passed.
  - Flutter: Home banner shows the loan book; Collect Payment / Due This Week / Overdue tiles show real counts; new Collections strip (due today / late / next 7 days, collected today) and This month cards (collected, given, borrowers); Recent loans are real loans and open the loan page (found and fixed: tapping a recent loan used to crash). Home reloads when you come back to it. Sample dashboard data removed. 8 new tests → 145 passed.
- 4 Dec 2026: **Step 9 built.**
  - Backend: `reports` module, `GET /reports/kamai` (month bars of a year, or year bars from the first loan year); cash basis from the ledger + payout; expected for the current month. 11 new tests → 399 passed (example from 3.9, payment split across months, undo, upfront interest, separate charges, byaj, cancelled / discount, year view, expected EMI + byaj, other lender).
  - Flutter: Reports tab is now real Kamai (Monthly / Yearly, year arrows limited to years with loans, total with interest / charges / penalty, "this month so far · ~expected", bars with the expected part light, tap for breakup); the Reports tab reloads when opened. Sample-data switch (USE_MOCK) removed — every screen now uses the real API. 7 new tests → 152 passed.
- 4 Dec 2026: **Step 10 built.**
  - Backend: `GET /reports/par` (book, PAR 1+/30+/90+, six buckets with count / late amount / balance / %, late loan list; bucket and search narrow only the list). 8 new tests → 407 passed (3.10 example gives 60 / 30 / 10%, book 0, due today, part-paid kisht, penalty, closed / cancelled / other lender, 180+).
  - Flutter: Reports tab now has two parts, Kamai and Risk (PAR); PAR shows the book, three PAR tiles, buckets with share bars (tap to list that bucket), search, late loans that open the loan page; refreshes when you come back. 7 new tests → 159 passed.
- 5 Dec 2026: **Owner change to Give loan.** Loan type choice is now EMI / One-time only; the Interest type choice is gone (always Flat, with a one-line note). App base URL moved to the laptop's new Wi-Fi IP 192.168.10.140. 3 new tests → 162 passed; analyze clean.
- 5 Dec 2026: **Step 11 built.**
  - Backend: `GET /reports/statement` (expected: kishte and byaj months due with paid / left; collection: payments with split and totals by mode; lent: amount, charges, upfront interest, handed over; overdue: late loans today). Cancelled loans and undone payments never appear; at most one year; other lenders never. 7 new tests → 414 passed (one earlier full run showed 31 time-outs only because Flutter build ran at the same time; run alone: all pass).
  - Flutter: `pdf` + `printing` packages; Report PDFs page (6 reports, This month / Last month / Last 3 months / This year / Choose dates, Kamai year or all years); PDF with lender name, period, summary boxes, table with totals, page numbers; shared through the phone. Home tile "Statements" is now "PDF Reports"; Reports tab has a PDF button. Debug APK builds with the new plugin. Found and fixed: the PDF button on the Reports tab broke its layout (theme makes outlined buttons full width). 17 new tests → 179 passed; analyze clean.
- 5 Dec 2026: Home: Byaj Calculator tile and Notifications icon removed (7 tiles now); found and fixed the HisabBook logo being cut off ("HisabB…") in the header. 1 new test → 180 passed; analyze clean.
- 5 Dec 2026: Server block for new Byaj / Reducing loans (`assertLoanTypeOffered` in loan.service, env `ALLOW_OLD_LOAN_TYPES`). `tests/loan_types_offered.test.js` (6): refused on preview and save, old-style request refused, EMI flat / amount / One-time still made, old byaj and reducing loans still open, pay, settle and count in PAR. 420 passed.
- 5 Dec 2026: **Collections paging.** Backend `GET /collections` takes `limit` (1–100, default 30) and `cursor`, returns `total` and `nextCursor` (5 new tests: pages of 2 in order, default one page, loans paid between pages, late order across pages, search + bad cursor / limit). App loads the next page near the end of the list (or at once when the first page is short), shows "All N loans shown", and "Could not load more · Try again" on a failure — found and fixed while testing: a failed page was retried in a loop. 5 new app tests.
- 5 Dec 2026: **Excel export.** Download reports page (was Report PDFs): PDF / Excel choice; `report_tables.dart` (shared tables), `xlsx_writer.dart` (zip of XML parts via `archive`), shared with `share_plus`. Home tile "PDF / Excel", Reports tab button "Download". Checked the files with SheetJS too (all six open; dates and money read as numbers). Found and fixed: sums written as 29499.989999999998 (now 2 decimals); PAR sheet said "PAR" twice. 21 new app tests → 206 passed; analyze clean.
- 5 Dec 2026: **Back button fix.** Owner saw "Page not found" after Back on the Reports tab. Cause: the app started at /home (or /login) and Flutter put a hidden "/" page under it; Back on Home went there. Fixed: `onGenerateInitialRoutes` (start with one page only); Back on Borrowers / Loans / Reports tabs goes to the Home tab first, Back on Home closes the app; an unknown page name shows "Go to Home" instead of a dead end. Also found: two Login lines overflowed with large phone text — now wrap. End-to-end check of Home → Collect Payment / Overdue / Due This Week against a real API (throwaway database) passed all 10 steps. `test/navigation_back_test.dart` (8) → 214 passed; analyze clean.
- 5 Dec 2026: Collect sheet button pinned (error message pinned with it); Login claim line removed. Found and fixed while testing on a small phone: amount lines ("Still to collect after this … ₹98,333.34") ran off the edge — amounts now stay right-aligned and wrap only past 60% of the line. 1 new test + Login check → 215 passed; analyze clean.
- 5 Dec 2026: "Kamai" → "Profit" in everything the lender sees; tests check no "Kamai" shows on the Reports tab and the report title / sheet / file name say Profit. 216 passed; analyze clean.

## Sign-off
- Plan approved: ___ / ___ / ___
