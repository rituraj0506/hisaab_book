# Graphs page (monthly pie) — tracker

Status: **built and tested — waiting for owner check on the phone**

## Ask (5W + H)
- **What:** a "Graphs" tile on Home opens a page with a pie of one month's money in: principal, interest, penalty, charges, with total in the middle, amount + % per part, profit line, ‹ month › arrows.
- **Why:** the owner sees at a glance how much came in and how much of it is earning.
- **Who:** the logged-in lender, own data only.
- **When:** by payment date (India time); undone payments never count.
- **Where:** backend `GET /reports/monthly?month=YYYY-MM`; app `lib/features/reports/presentation/pages/graphs_page.dart`, route `/reports/graphs`, tile in the Home feature grid (8th tile).
- **How:** sum of the payments' allocation parts for the month. Charges / upfront interest cut at payout are **not** money in, so they stay out of the pie (the Profit report still counts them); the page says so.

## Decisions
| Date | Who | Decision |
|---|---|---|
| 7 Dec 2026 | owner | Pie only for now (no 6-month bar chart) |
| 7 Dec 2026 | owner | Entry point: a tile in the Home feature grid |

## Design notes
- Colours in fixed order: principal blue `#257DE0`, interest orange `#F47230`, penalty aqua `#00B894`, charges yellow `#F2A600`. Checked with the palette validator for the ring's neighbours (incl. charges ↔ principal): colour-blind ΔE ≥ 11.8, normal ΔE ≥ 23.8. Orange and yellow are close, but never side by side unless penalty is 0; the legend rows (name + amount + %) and the 2 px white gaps carry identity anyway.
- Percents are whole numbers that add up to 100 (largest remainder); a part with money but < 0.5% shows "<1%".
- Tap a slice or a legend row: that part is shown in the middle, others fade; tap again for the total.
- Arrows stop at the first month with a payment and at this month.

## Tests
- Backend `tests/monthly.test.js` (5): login / bad month / empty month; split with kisht + penalty paid apart and fee at payout not counted; separately collected charges; month edges, two loans, undo, other lender; future month.
- App `test/graphs_test.dart` (10): model, percents, empty month, request `month=YYYY-MM`, page totals / rows / profit, tap row and slice, arrows and limits, error + Try again, screen-reader label. `test/dashboard_test.dart`: Graphs tile opens the page for this month and back returns Home.
- Totals at the end: backend 465, app 271, all pass.

## Log
- 7 Dec 2026: built (backend → tests → app → tests → screenshot checked).
