# Collections and Overdue by date / month / range — tracker

Status: **Steps A (backend) and B (app) built and tested; phone checklist written — waiting for deploy + owner check on the phone**

Client requirement #2 (new set), 11 Dec 2026. Screenshot from the client: a "Collection Done" screen —
"Search by Date" box, a "Total Collection ₹62,782" card, then one card per payment with
**Reg. No.** (vehicle number) on top, Customer Name, Type (EMI), Agreement No., Amount.

## 1. Ask (5W + H)
- **What:** Home → Collect Payment no longer opens Today / Late / Next 7 days. It opens a date-wise
  screen: pick one date, a month, or a from–to range; see the total and one card per entry. The
  same pattern for Overdue.
- **Why:** the lender wants to see "what was collected on 02/12" or "this month", and the late
  amounts of a day / month / range — like the client's other app.
- **Who:** the lender; their own data only.
- **Where:** Home tiles Collect Payment and Overdue → the Collections screen (app). Backend: a new
  date-wise collections list (the data already exists in the Collection and Expected reports).
- **When:** dates are India dates (as everywhere).
- **How done:** a date / month / range gives the right total and the right cards (each with the
  vehicle number from requirement #1, or "Reg. No. pending"), search inside, paging for long
  months, and Collect from a card still works.

## 2. What is there today (read only)
- Collections screen: tabs Today / Late / Coming up (3 / 7 / 15 days), search, paging, summary,
  Collect on each card. Home tiles: Collect Payment → Today, Overdue → Late, Due This Week → Coming up.
- Backend already has, by date range: payments received (Collection report rows: date, loan,
  borrower, mobile, mode, amount, split) and kishte due (Expected report rows: due date, loan,
  borrower, due / paid / left).

## 3. Design (recommended — depends on Q1–Q4)
One screen, two or three tabs, each with the same date picker on top:
- **Date picker row:** Today · Yesterday · This month · Last month · Pick a date · Pick a range
  (chips), with the chosen dates shown like the screenshot ("Search by Date 02/12/2026").
- **Total card:** like the screenshot ("Total Collection ₹62,782"), plus the count.
- **Cards** like the screenshot: Reg. No. on top (vehicle number, or "Reg. No. pending" / none for
  non-vehicle loans), Customer Name, Type, Agreement No. (= loan number), Amount; tap → loan page.
- **Collected** tab ("Collection Done"): payments received on those dates (undone ones left out).
- **To collect** tab: kishte falling due on those dates, with what is still left; Collect button.
- **Overdue:** same screen pattern — kishte whose due date is in the chosen dates and that are still
  unpaid (late today); total late amount; Collect button.
- Search (name, mobile, loan no., vehicle no.) and paging stay.

## 3b. Final design (after the owner's answers)
- **Collect Payment** (Home tile): the same kind of list as today's Collections — what is still to
  collect, with a Collect button — but for **any date the lender picks**: today (default), a past
  or future date, a month, or a from–to range. Today / Late / Next 7 days tabs are **removed**.
- **Overdue** (Home tile): the same screen pattern; shows kishte whose due date is in the chosen
  date / month / range and that are **still unpaid today**. Default: all late kishte till today.
- **Due This Week** (Home tile): opens Collect Payment with the next 7 days already chosen.
- Date choice: chips **Today · This month · Pick date · Pick range** (Overdue: **All late** instead of
  Today), the chosen dates shown like the screenshot ("Search by Date 02/12/2026"); at most 1 year.
- **Total card** like the screenshot: total still to collect (Overdue: total late), and how many loans.
- **One card per loan** like the screenshot: **Vehicle no.** on top only when the loan has one (no
  "Reg. No."), Customer name (+ mobile), Type, Agreement No. (= loan number), Amount (still due in
  the chosen dates), the due dates / days late, **Collect** button; tap → loan page.
- Search (name, mobile, loan no., vehicle no.) and paging stay.

## 4. Risks
| Risk | Guard |
|---|---|
| Home numbers and Collections stop matching | Home keeps its own numbers; "Today" on the new screen = Home "due today" / "collected today" — tested to match |
| A month with many entries | server paging + totals for the whole range |
| Old app versions | the old /collections call stays as it is; the new list is a new call |

## 5. Steps
| Step | What | Status |
|---|---|---|
| 11 Dec 2026 | owner | Q1: Collect Payment shows what is still to collect (like today's Collections), for any chosen date / month / range |
| 11 Dec 2026 | owner | Q2: Overdue = kishte due on the chosen date(s) and still unpaid; today or any past date / range |
| 11 Dec 2026 | owner | Q3: remove the Today / Late / Next 7 days tabs (date choice replaces them) |
| 11 Dec 2026 | owner | Q4: no "Reg. No." field — a card shows the loan's own vehicle number as "Vehicle no." only when the loan has one; nothing when it has none. Requirement #1 Step C (PDFs) goes first; Q1–Q3 still open |
| A | Backend: date-wise list (collected / to collect / overdue) with totals, search, paging, vehicle no. Tests | [x] built, 11 new tests, backend 715 pass |
| B | App: new screen with the date picker, total card, cards like the screenshot; Home tiles open it. Tests + screenshots | [x] built, app 355 pass, screenshot checked |
| C | README, tracker, phone checklist | [x] README (Step A), tracker, checklist below |

## 6. Questions for the owner
- **Q1** On "Collect Payment", which lists? (a) only "Collection Done" (money received) like the
  screenshot; (b) only "To collect" (kishte due on those dates); (c) both as two tabs
  (recommended).
- **Q2** Overdue by date means: kishte that fell due on the chosen date / month / range and are still
  unpaid today — right? (Or loans that are late as of that date?)
- **Q3** Remove Today / Late / Next 7 days fully, or keep them as quick chips next to "Pick date /
  Pick range" (recommended: chips Today · This month · Pick date · Pick range, so nothing is lost)?
- **Q4** Card fields like the screenshot: Reg. No. = vehicle number, Agreement No. = loan number,
  Type = EMI / One-time, Amount = paid (Collected) or still due (To collect / Overdue). Okay?

## 7. Decisions
| Date | Who | Decision |
|---|---|---|

## 9. Phone checklist (test account, after deploy)
1. Home → Collect Payment: today's date in "Search by Date", total = Home "due today"; cards show Vehicle no. only for loans that have one.
2. Next 7 days / This month / Pick date (a past date, a future date) / Pick range → totals and cards change.
3. Switch to Overdue: All late = Home "late"; pick one past date → only that day's late kishte; days late in red.
4. Search by name, loan no., and part of a vehicle number.
5. Collect from a card → amount filled in; after saving the list and total update; Receipt from the snackbar.
6. Tap a card → loan page; Back → list reloads.
7. Scroll down: the date controls scroll away, cards get the screen; a long month loads more as you scroll.

## 8. Log
- 11 Dec 2026: **Step B built.** App: `dues_models.dart` (DuesMode, DuesPreset, DuesDates with texts like 02/12/2026, DueItem / DueKisht, DuesData with paging), `CollectionsRepository.loadDues` (GET /collections/dues), `DuesCubit` (mode, presets Today / All late / Next 7 days / This month, picked date / range capped at a year, search, paging, switching mode keeps a picked range), new `CollectionsPage` (To collect / Overdue switch, chips, "Search by Date" box, navy total card, cards like the client screen: Vehicle no. strip only when the loan has one — no Reg. No., Customer name, Type, Agreement no., Amount / Late amount, kisht dates or days late, mobile, penalty apart, Collect ₹… button). Home tiles: Collect Payment → today, Overdue → all late, Due This Week → next 7 days. Old Today / Late / Next 7 days tabs and the old cubit removed (the old /collections models and HTTP test stay: the server still answers older app versions). Found while checking the screenshot: the controls took half the screen — they now scroll away with the list. Tests (`collections_test.dart`): preset dates and texts, dues answer and paging join, HTTP query, cubit (mode switch, range cap, picked date), screen (today + total + cards + no Reg. No. + old tabs gone, Overdue tile + switch, Due This Week + This month, pickers open, search, error + Try again, paging 5 in pages of 2, Collect fills the amount and reloads, tap card reloads on return); 3 older tests moved to the new titles / Collect amount. App 355 pass, analyze clean.
- 11 Dec 2026: **Step A built.** `dues.service.js` + GET /collections/dues (mode collect / overdue, from / to with defaults, max 1 year, search incl. vehicle / chassis no., sort: collect soonest first / overdue most days late first, cursor paging, total for all pages). Kisht only; open loans only; byaj loans by month. Isolation sweep: route added to its list. Tests (`collections_dues.test.js`, 11): inputs, empty, today = Home due today, past range / future date / both, part payment / paid / settled, penalty left out, overdue default = Home late (order by days late), one past date / range capped at yesterday / today alone empty, search (name, loan no., vehicle no.) with total, paging by 1 with stable total + bad cursor, other lender. Backend 704 → 715. README row added.
- 11 Dec 2026: owner answered Q1–Q3; final design written (3b).
- 11 Dec 2026: requirement + screenshot received; current screen and backend data read; plan written; Q1–Q4 sent.

## Step D — Simple date box (owner, 11 Dec 2026) ✅
- Removed the "To collect / Overdue" switch and every preset chip (Today, All late, Next 7 days, This month, Pick date, Pick range).
- One date box: by default Today (Collect) / All late EMIs (Overdue). Tap = one date, "Range" = from–to, ✕ = back to default.
- Home "Next 7 days" tile still opens that range (box shows the dates, ✕ → Today).
- App only, no backend change. Tests: collections_test (16), full app suite green.
- Phone check: open Collect payment → Today shown, no tabs; pick a date; pick a range; ✕; open Overdue → "All late EMIs".

## Step E — No repeats on Home (owner, 11 Dec 2026) ✅
- Removed the "Due This Week" tile (it only opened Collect payment on the next 7 days; Range does that now). Grid: 7 tiles.
- Collections strip on Home: only "Due today" and "Late" boxes (+ Collected today); "Next 7 days" box removed.
- Unused presets `nextWeek` / `thisMonth` removed; an old "upcoming" link opens Collect payment on Today.
- App only, no backend change (dashboard `upcoming` field is just ignored). Tests: dashboard_test, collections_test; full app suite green (357).
- Phone check: Home shows no "Due This Week" tile and no "Next 7 days" box; Due today / Late boxes open the right screens.

## Step F — "Loan for" on cards, lender mobile on reports, part/extra payment check (owner, 11 Dec 2026) ✅
- Collect payment / Overdue cards: "Loan for: Business" (or the lender's own Other text); older loans without a purpose show no line.
- Reports PDF + Excel: under the title "Ramesh Traders · Mobile: 98…" (signed-in lender's mobile; just the name if none).
- Confirmed (no code change): a payment goes to the oldest unpaid EMI first, the rest ahead as advance;
  less than an EMI leaves it partly paid (late after its date); more than the whole loan is refused.
  Backend test "owner case: less one month, more another" (₹2,000 EMI: 1100, 1100, 5000; and 3000).
- Tests: app 359 green, backend 718 green. App only change → no backend deploy needed.
- Phone check: Collect payment card shows "Loan for"; make a report PDF → lender mobile at top.
