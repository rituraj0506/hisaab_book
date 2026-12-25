# Client requirements — report filters (18 Dec 2026)

Flow: WORKING_WITH_CLAUDE.md. Owner: Kishan (signs off). App text: professional English.

## The ask (5W+H)
- **What:** (R1) time filter on Overdue, Interest, Penalty and Profit downloads; (R2) Excel
  download next to the PDF icon in Risk (PAR) → Late by days; (R3) Paid / Unpaid filter in
  Expected repayments download.
- **Why:** the client wants month-wise reports and lists of who still owes.
- **Where:** app Reports → Download reports, Reports → Risk (PAR); backend `/reports/statement`,
  `/reports/kamai`.
- **Who:** the lender (client). Owner signs off.
- **Done =** each filter gives the right rows and totals in PDF and Excel, tests pass, phone check.

## Owner decisions (18 Dec 2026)
- D1 Overdue with dates = late EMIs **due in the range** and still unpaid today.
- D2 Interest / Penalty with dates = interest / penalty of EMIs **due in the range**
  (byaj: months due in the range).
- D3 Overdue / Interest / Penalty get an **"All time"** chip, selected by default (= old report).
- D4 Profit uses the same time chips as the other reports (This month … Choose dates); the old
  "Year 2026 / All years" chips are removed (the Graphs page keeps the yearly view).
- D6 Profit gets the "Assigned to" filter in Download reports only (not on the Graphs page).
- D5 Expected: All / Paid / Unpaid. Unpaid = anything left (part-paid counts as Unpaid).
- Every new option is optional on the server: an old APK gets the old reports.

## Phase 1 — Excel for a risk bucket + Paid / Unpaid (exit gate: tests green, phone check)
- [x] 1.1 Backend: `show=all|paid|unpaid` on expected; rows and totals filtered; tests.
- [x] 1.2 App: All / Paid / Unpaid chips on Expected; period line says the filter; tests.
- [x] 1.3 App: Excel icon next to the PDF icon on each late bucket (`.xlsx` file); tests.
- [ ] 1.4 Phone check (owner).

## Phase 2 — time filter on Overdue, Interest, Penalty, Profit (exit gate: tests green, phone check)
- [x] 2.1 Backend: overdue / interest / penalty accept optional `from` + `to` (max 1 year).
- [x] 2.2 Backend: kamai accepts `from` + `to` → month rows inside the range.
- [x] 2.3 App: time chips (+ "All time") for these reports; period line; tests.
- [x] 2.5 Profit by "Assigned to": backend `assignedTo` on `/reports/kamai` (payments, charges kept
  at payout, this month's expected); app dropdown on Profit; tests.
- [ ] 2.4 Phone check (owner), Profit + Assigned to included.

Rollback: previous Render deploy + previous APK. No data changes.

## Sign-off
- Phase 1: ___ / ___ / ___
- Phase 2: ___ / ___ / ___

## Change log
- 18 Dec 2026: tracker created, decisions D1–D5 recorded.
- 18 Dec 2026: Phase 1 + 2 code done. Backend `tests/report_filters.test.js` (14), full suite 804/804.
  App `test/report_filters_test.dart` (12), `par_bucket_pdf_test.dart` (+Excel), full suite 426 pass.
  Old tests that pinned old decisions updated: `report_pdf_test.dart` (overdue had no dates; Profit had
  "All years").
- Notes: byaj penalty with dates = automatic penalty of late months in the range; paid / waived
  counted against the oldest month first; penalty added by hand on byaj loans shows only in All
  time (it has no month). Interest taken upfront counts on the loan date.
- **Deploy order: backend first, then the APK.** An old server ignores the new options and would
  quietly send the all-time / all-rows report to a new APK.
- 18 Dec 2026: D6 Profit by "Assigned to". Backend report_filters.test.js +3 (17), full suite 807/807.
  App report_dealer_test.dart ("Profit has no dealer filter" replaced by 2 tests that pick a dealer /
  AK Finance), report_filters_test.dart period line; full suite 427 pass. Graphs page unchanged.
