# Client requirements (6 Dec 2026): penalty apart, interest / penalty reports, statement, receipt — tracker

Status: **Steps A–D built and tested — all 5 client requirements done; waiting for owner check on the phone**
Builds on: `LOANS_EMI_COLLECTIONS_TRACKER.md` (steps 1–11 done).

## 1. Ask (5W + H)

| | |
|---|---|
| **What** | (R1) Penalty shown and paid **separately** from the kisht in Collect payment; part payment of penalty (₹500 of ₹2,000 → ₹1,500 left). (R2) Interest report: per customer, interest total / paid / left — PDF + Excel. (R3) Penalty report: per customer, penalty total / paid / left — PDF + Excel. (R4) Share a professional **statement** with a borrower: paid so far, left, kishte paid / left, interest, penalty. (R5) Share a **receipt** for a payment, right after collecting (and later from history). |
| **Why** | Borrowers get confused when penalty sits inside the kisht amount; the lender needs proof (receipt) and a clean statement to send on WhatsApp. |
| **Where** | Backend `modules/loans/engine/allocation.js`, `payments`, `loans`, `reports/statement.service.js`; Flutter `payments` (Collect sheet, history), `loans` (detail, kisht sheet), `borrowers` (profile), `reports` (tables, PDF, Excel), new `documents` (receipt + statement PDF). |
| **When** | After owner says "go"; 4 steps (section 6), each approved before the next. |
| **Who** | Lender uses the app; borrower receives the receipt / statement (PDF or WhatsApp text). |
| **How** | Same as before: backend first with tests, then Flutter with tests, screenshots checked, owner checks on the phone. |

## 2. How things work today (checked in code)

- A payment is split **charges → (oldest kisht) penalty → interest → principal** (`allocateSchedulePayment`, owner decision P1 of 3 Dec). So a ₹1,000 payment on a kisht with ₹200 penalty pays ₹200 penalty first and only ₹800 of the kisht.
- The kisht amount the app shows ("Late ₹…", "Next kisht ₹…", kisht sheet "due") **includes** the penalty (`kishtDuePaise` adds the penalty left).
- A kisht with unpaid penalty stays "late" even when its principal + interest are paid.
- Automatic penalty is never stored; it is worked out from due date + grace and the day the kisht's principal + interest were cleared (`clearedOn`). This part does **not** change.
- Byaj loans (old ones only): charges → penalty → byaj → principal.

## 3. Design

### R1 — Penalty apart from the kisht (biggest change: money rule)

**Money rule (new, replaces P1 order for penalty):**
- A payment has a **purpose**: `kisht` (default) or `penalty`.
  - `kisht`: charges still pending → oldest unpaid kisht **interest → principal** → next kisht. **Never touches penalty.**
  - `penalty`: only penalty, oldest kisht's penalty first; any amount up to the penalty left (part payment allowed). ₹500 on ₹2,000 → ₹1,500 left.
  - More than allowed for that purpose → refused with the exact limit (e.g. "Penalty left is ₹1,500. Enter ₹1,500 or less.").
- Kisht status, "late", days late, PAR, Collections "late" amount: from **principal + interest only**. Penalty left is shown on its own line, never inside a kisht amount.
- Loan **total left** = kishte left + penalty left + charges (shown as two lines: "Kishte ₹X" and "Penalty ₹Y").
- Settle early: still collects everything (kishte + penalty + charges), each shown on its own line (already so in the quote).
- Undo of a penalty payment: puts the penalty back (allocation per kisht is already stored).
- Old payments already saved keep their split (nothing is rewritten).
- Byaj (old loans): `kisht` purpose = charges → byaj → principal; `penalty` = penalty only. Same idea.

**Screens:**
- Collect sheet: on top a **"Paying for"** choice — **Kisht / EMI** · **Penalty** (Penalty shown only when penalty is left).
  - Kisht: chips "Late ₹X" (kishte only), "Next kisht ₹Y", "Full kishte ₹Z"; a separate grey box "Penalty due ₹2,000 — collect it separately".
  - Penalty: box "Penalty due ₹2,000 (kisht 3: ₹1,000, kisht 4: ₹1,000)"; chips "All ₹2,000"; amount field; split shows "Penalty ₹500 · Penalty left after this ₹1,500".
- Loan detail: "Still to collect" split into **Kishte** and **Penalty** lines; kisht chips show penalty as a small red tag, not added to the amount.
- Kisht sheet: Amount / Paid / Left (kisht) and a separate Penalty block (auto, added, paid, waived, left) — Add / Waive stay.
- Collections card: "₹3,300 late" (kishte only) + "Penalty ₹2,000 pending" line; "Collect" = kishte amount.
- History: penalty payments show as "Penalty received ₹500".

### R2 / R3 — Interest and Penalty reports (PDF + Excel)
Two new choices on the Download reports page, with **Open loans / All loans** filter:

| Report | Rows (one per loan, grouped by customer with a customer subtotal) | Columns |
|---|---|---|
| **Interest** | Borrower, mobile, loan no, type | Interest total, Paid, Waived (discount), **Left** |
| **Penalty** | Borrower, mobile, loan no | Penalty total (auto + added), Paid, Waived, **Left** |

- Interest total (EMI / one-time) = scheduled interest of the loan; paid = interest received (+ upfront interest); waived = settle discount; left = total − paid − waived. Byaj (old loans) = byaj counted up to today, paid, left.
- Penalty total as of today (automatic + added by hand); paid; waived; left.
- Totals row at the bottom. Cancelled loans never; closed loans only with "All loans".
- Same tables feed PDF and Excel (as all other reports).

### R4 — Statement to share with a borrower
- **Loan statement** (loan detail ⋮ → "Share statement") and **Borrower statement** (borrower profile → "Share statement", all that borrower's loans).
- PDF, professional layout: lender (business name, mobile), borrower (name, mobile), "as of" date; per loan:
  - Summary: loan amount, given on, type, kisht amount × count, interest total;
  - **Paid so far** (principal, interest, penalty, charges), **Left** (kishte, penalty), kishte paid / left (e.g. 4 of 12), late kishte and days, next due;
  - Interest: total / paid / left; Penalty: total / paid / waived / left;
  - Kisht table (no, due date, amount, paid, left, status) and payment list (date, mode, amount, split).
- Share sheet: PDF (WhatsApp, Drive, print) + a short WhatsApp text summary option.
- Made on the phone from data the app already gets (`GET /loans/:id`, `/transactions`); a borrower statement needs one new endpoint for all loans of a borrower with kishte.

### R5 — Payment receipt
- After Collect succeeds: the "received" message gets a **"Share receipt"** button; every payment in History also gets **Receipt**.
- Receipt PDF (small page): receipt no, date & time, lender name + mobile, borrower name + mobile, loan no, amount in figures **and words** (₹4,400 — Four thousand four hundred rupees), mode, note, where it went (kisht interest / principal / penalty / charges, which kishte), **balance after**: kishte left, penalty left, next due date & amount. Undone payment → receipt shows **CANCELLED**.
- Also "Share as text" (WhatsApp message with the same key lines).
- Receipt number: per lender serial **R-0001, R-0002 …**, given by the server when the payment is saved (never reused, also after undo).

## 4. Edge cases (each gets a test)

**R1 penalty apart**
1. Kisht ₹1,100 + penalty ₹200; pay ₹1,100 as kisht → kisht paid, penalty ₹200 still left, kisht status paid, loan not late.
2. Penalty ₹2,000; pay ₹500 as penalty → ₹1,500 left; pay ₹1,600 as penalty → refused ("₹1,500 or less").
3. Pay as penalty when penalty is 0 → refused (and the app hides the option).
4. Penalty on kishte 3 and 4 (₹1,000 each); pay ₹1,500 penalty → kisht 3 ₹1,000, kisht 4 ₹500 (oldest first).
5. Kisht payment more than kishte left (penalty not counted) → refused with the kishte limit.
6. All kishte paid, penalty left → loan stays open (see Q2), shows "Only penalty ₹X left"; not late; not in PAR.
7. Undo a penalty payment → penalty left back to before; undo a kisht payment → unchanged behaviour.
8. Back-dated kisht payment in grace → automatic penalty disappears (P6 still works).
9. Waive part of a penalty, then pay the rest → loan clears.
10. Settle early with penalty left → quote shows penalty line; settle pays it; loan closes.
11. Pending charges (P13) still taken first from a kisht payment; never from a penalty payment.
12. Byaj old loan: kisht payment skips penalty; penalty payment only penalty.
13. Collections / PAR / Home: late amount and days from kishte only; penalty shown apart.
14. Old payments (made under the old rule) still show their old split and undo correctly.

**R2 / R3 reports**
15. Interest: loan A (18% on ₹1,00,000 = ₹18,000) after 2 kishte → total 18,000, paid 3,000, left 15,000.
16. Upfront-interest loan → interest fully paid at payout; left 0.
17. Settled early with ₹15,000 discount → waived 15,000, left 0.
18. Penalty: ₹2,000 total, ₹500 paid, ₹300 waived → left ₹1,200.
19. Customer with two loans → two rows + customer subtotal.
20. Open / All filter: closed loans only in All; cancelled never; other lenders never.
21. Empty → "Nothing in this time" row; PDF and Excel both.

**R4 statement**
22. Statement numbers equal the loan screen (same API data).
23. Loan with no payments; closed loan; loan with penalty; byaj old loan.
24. Borrower with 3 loans → 3 sections, grand totals; deleted borrower → still allowed? (Q3).
25. Long history → several pages, header repeats.

**R5 receipt**
26. Receipt after collect: number R-0001, then R-0002 for the next payment (any loan of the lender).
27. Amount in words: ₹1,00,000.50 → "One lakh rupees and fifty paise".
28. Penalty payment receipt says "Penalty"; kisht receipt lists kishte.
29. Undone payment → receipt marked CANCELLED; number not reused.
30. Settlement receipt shows discount and "Loan closed".
31. Two lenders: each has their own R-0001.

## 5. Questions for the owner (answers needed before code)

| # | Question | My recommendation |
|---|---|---|
| Q1 | A normal (kisht) payment should **no longer pay penalty first**; penalty is paid only when "Penalty" is chosen. This changes the 3 Dec rule (penalty → interest → principal). OK? | **Yes** — matches the client's request; penalty never hides inside a kisht. |
| Q2 | All kishte paid but penalty left: loan stays **open** until the penalty is paid or waived, or **closes** and the penalty is dropped? | **Stays open**, shown as "Only penalty ₹X left" (money is not lost silently). |
| Q3 | Statement: per **loan** only, or also per **borrower** (all loans together)? | **Both** (borrower statement from the profile). |
| Q4 | Receipt / statement language: English, or Hinglish labels? | **English** (professional, as the rest of the app); WhatsApp text can be English too. |

## 6. Step-wise plan (backend → tests → Flutter → tests → screenshots → owner check)

| Step | Req | Backend | Flutter | Status |
|---|---|---|---|---|
| A | R1 | Payment `purpose` kisht / penalty (settle = all); new allocation; kisht `due`, status, late, PAR, Collections, Home from interest + principal; loan `kishteLeft`, `penaltyLeft`, `penaltyTotal/Paid/Waived`; per kisht `penaltyLeft`; waiving the last penalty closes the loan; ledger `purpose`. 12 new / changed tests → 437 passed | Collect sheet "Paying for" (Kisht / Penalty), penalty box with "Collect penalty", kisht-only chips, "All penalty", "Penalty left after this"; loan header Kishte / Penalty pills; kisht sheet penalty box; "Only penalty ₹X left"; Collections penalty line; history "Penalty received"; messages. `test/penalty_apart_test.dart` (13) → 229 passed | [x] built 6 Dec 2026, owner phone check pending |
| B | R5 | `ReceiptCounter` per lender, `receiptNo` taken inside the payment transaction (a failed save never burns a number; undo keeps it; never reused); `balanceAfter` snapshot (kishte / penalty / charges / total / closed / late / next due) stored with the payment; both in payment + history responses. `tests/receipt.test.js` (11) → 448 passed | `documents/amount_words.dart` (Indian words), `receipt.dart` (data, WhatsApp text, A5 PDF, CANCELLED banner), `receipt_sheet.dart` (preview, Share PDF, Share as text); "Receipt" on the received message (loan page + Collections) and on every payment in History. `test/receipt_test.dart` (10) → 239 passed | [x] built 7 Dec 2026, owner phone check pending |
| C | R4 | `GET /loans/:id/statement`, `GET /borrowers/:id/statement?scope=all|open` (deleted borrower too; cancelled loans never); every loan now has `interestSummary` {total, paid, waived, left} and `principalPaid`; ledger oldest first, undone payments marked, no reversal rows; money received split. `tests/statement_share.test.js` (9) → 457 passed | `documents/statement_models.dart`, `statement.dart` (A4 PDF: lender, borrower, totals, per loan facts / Money table Principal-Interest-Penalty-Charges total-paid-waived-left / kishte / payments with receipt no; WhatsApp text), `statement_sheet.dart` (summary, All loans / Open only, Share PDF / text). Loan ⋮ menu "Share statement" (closed loans too), borrower profile icon. `test/statement_test.dart` (11) → 250 passed | [x] built 7 Dec 2026, owner phone check pending |
| D | R2, R3 | `GET /reports/statement?type=interest\|penalty&scope=open\|all`. Tests: 15–21 | Two report choices + Open / All; PDF + Excel from the shared tables. Tests | [x] built, tests pass |

Order reason: A changes the numbers everything else prints, so it goes first; the receipt (B) needs A's split; the statement (C) reuses the receipt pieces; reports (D) last.

## 7. Risks
- R1 changes a money rule that 30+ tests check today → every changed expectation is written down in the step's log; old saved payments are never rewritten.
- PAR / Collections numbers move (penalty no longer counts as late) → called out to the owner after step A.
- Receipt numbers must never repeat → server counter (atomic), tested with parallel payments.

## 8. Decisions
| Date | Who | Decision |
|---|---|---|
| 6 Dec 2026 | owner | Q1: a kisht payment never pays penalty; penalty is paid only when "Penalty" is chosen, any part (replaces the penalty-first part of the 3 Dec P1 order) |
| 6 Dec 2026 | owner | Q2: all kishte paid but penalty left → loan stays open ("Only penalty ₹X left") until paid or waived |
| 6 Dec 2026 | owner | Q3: statement per loan and per borrower (all loans) |
| 6 Dec 2026 | owner | Q4: receipt and statement in English |

## 9. Log
- 7 Dec 2026: **Step D built.** Backend: `/reports/statement` types `interest` and `penalty`, `scope=open|all` (default open), no dates (as of today); one row per loan sorted by customer, `customers` subtotals, totals {customers, loans, total, paid, waived, left}; penalty report leaves out loans that never had penalty; 3 new tests. App: "Interest (by customer)" and "Penalty (by customer)" in Download reports with an Open loans / All loans choice; PDF and Excel tables with a bold subtotal row for a customer with 2+ loans and a total row. Found and fixed: wide reports (Collection, Loans given, these two) were made as a tall page with the text turned sideways (looks wrong on a phone) — now a real wide A4 page. Tests: backend 460, app 261, all pass.
- 7 Dec 2026: **Step C built.** Statements for a loan and for a borrower (all loans or open only). Interest summary added to every loan response (EMI: scheduled total, paid incl. upfront, waived = settle discount; byaj: counted up to today) — Step D reuses it. The loan menu now also shows on closed loans (only "Share statement"); one older test changed for that.
- 7 Dec 2026: **Step B built.** Receipt numbers R-0001… per lender (tests: order across loans, same key → same number, refused payment burns none, undo never reused, two lenders, 4 payments at once all different); balance after each payment kept, so a receipt from History shows the numbers of that moment (later payments do not change it); older payments without number / balance are handled. App: receipt sheet and PDF (A5: lender name + mobile, receipt no, date and time, borrower, loan, for, mode, note, amount in figures and words, where it went, after this payment: kishte / penalty / total / late / next due), WhatsApp text. Found and fixed: a SnackBar with a button stays on screen forever in this Flutter version — the "received" message now goes away after 8 s (`persist: false`).
- 6 Dec 2026: **Step A built.** Backend: `allocation.js` purposes (kisht never takes penalty; penalty only, oldest first, any part; `all` for settle), `tooMuch` messages per purpose; `planPayment`/preview/collect take `purpose` (default kisht), stored on the transaction and shown in history; `kishtDuePaise` = interest + principal; `scheduleBalance` gives kishte / penalty / total; responses add `kishteLeft`, `penaltyLeft`, `penaltyTotal`, `penaltyPaid`, `penaltyWaived` (+ per kisht `penaltyLeft`); overdue amounts and Collections "collect now" without penalty; Collections item `penalty`; Expected repayments report = kisht only; waive that leaves nothing closes the loan. Tests changed to the new rule: "a payment clears the penalty first" → "a kisht payment never touches the penalty", "closing needs penalties paid" → "loan stays open until penalty is paid", byaj "paid first" → "paid only as penalty", collections late amount 2,300 → 2,200 + penalty 100, profit test pays its ₹500 penalty separately, messages. App: as in the step row; also found and fixed: the split card repeated the same amount twice when there was no penalty (now the kishte / penalty lines show only when penalty is involved).
- 6 Dec 2026: client requirements received; current code checked (allocation, kisht due, statuses); plan written; questions Q1–Q4 sent to owner.
- 6 Dec 2026: owner answered Q1–Q4, all as recommended.
