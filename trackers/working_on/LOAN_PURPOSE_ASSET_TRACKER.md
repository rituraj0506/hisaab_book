# Loan purpose + vehicle / asset number — tracker

Status: **Steps A–D done — waiting for deploy + owner check on the phone**

Client requirement (new set, #1 of 4–5), 11 Dec 2026.

## 1. Ask (5W + H)
- **What:** every loan says what it is for (E-rickshaw, Battery, Self finance …) and can carry the
  vehicle / asset number (e.g. UP32AB1234) and a few details (battery serial, model).
- **Why:** the lender finds a borrower by the vehicle number (on the road, at a battery shop), and
  the PDFs (receipt, statement, reports) show what the loan was for and which vehicle.
- **Who:** the lender (owner) enters and edits it; the borrower sees it on the receipt / statement.
- **Where:** Give loan form, loan page, borrower list + loans list + Collections search,
  receipt / statement PDF + WhatsApp text, reports PDF / Excel. Backend loans API.
- **When:** at Give loan; the number can be added later (the e-rickshaw is often bought after the
  money is given and the number comes days later).
- **How done:** search by part of a vehicle number finds the borrower and the loan; the number and
  purpose show on every PDF; an empty number can be filled later with a record of who changed what;
  no money number of any loan changes; all old loans keep working.

## 2. What is there today (read only)
- A saved loan never changes (decision P8). It has `note` (free text, 500) but no purpose / asset.
- Borrower list: the app loads all borrowers and filters on the phone by name / mobile / village.
- Loans list search (server): loan number, borrower name / mobile. Collections search (server):
  name, mobile, loan number.
- Receipt / statement show "Loan-5 · Monthly EMI"; reports have no purpose column.

## 3. Design (recommended)
**On the loan, not on the borrower.** One borrower can have an e-rickshaw loan and later a battery
loan; the vehicle belongs to the loan; when the loan closes the vehicle goes with it. The borrower
search still finds the person through their loans.

**No dummy number — the number often comes 1–2 months after the loan** (owner, 11 Dec 2026: an
e-rickshaw loan is given first, the registration number arrives a month or two later). So:
- purpose is chosen at Give loan; vehicle / chassis number can be left empty ("add later");
- a vehicle loan (E-rickshaw / Two-wheeler) with no vehicle number shows **"Number pending"** on its
  card and loan page, with **days since the loan** ("Number pending · 38 days");
- a **"Number pending" list** (filter on the Loans tab, and a count on Home) so none is forgotten;
- the receipt / statement of such a loan says "Vehicle no.: pending" (never a made-up number);
- when the number comes: loan page → Edit → type it → saved with a history line; from then on it
  is searchable and on every new receipt / statement.
A dummy number would show on receipts, match wrong searches and clash with the real one.

Fields on the loan (all optional, so old loans and quick loans are fine):
- `purpose`: one of a fixed list + Other — *E-rickshaw, Battery, Two-wheeler, Self finance
  (personal), Business, Mobile / electronics, Other* (Other asks a short text). **Q1**
- `asset.number`: vehicle / registration number. Saved as typed (shown nicely, e.g.
  "UP 32 AB 1234") and also cleaned for search (`UP32AB1234`: capitals, no spaces / dashes).
- `asset.chassis`: chassis number (owner Q2), saved as typed + cleaned for search, like the vehicle number.
- `asset.details`: short text — model, motor / battery serial …

**Editing later, money untouched.** A new narrow call `PATCH /loans/:id/asset` changes only
purpose / number / details — never amount, interest, kishte (P8 stays true for money). Each change
is kept in the loan's history ("Vehicle number: pending → UP32AB1234, 12 Dec"). Allowed on open and
closed loans; not on cancelled ones.

**Same vehicle or chassis number on two open loans:** a warning ("UP32AB1234 is already on Loan-3
of Ramesh"), and the lender can go on (owner Q3).

**Search everywhere by number** (part of it, any spacing / case):
- Borrower list (app filters on the phone): each borrower in the list carries its loans' numbers.
- Loans list and Collections (server search).

**Receipt: a mobile number in every part** (owner, 11 Dec 2026) so whoever holds it can call: the
lender's name **and mobile at the top** (today only at the bottom), the borrower's mobile next to the
name, and the contact line at the bottom — in the PDF and the WhatsApp text, also on the statement
header.

**Shown on:** Give loan review, loan page header + loan card, borrower profile loan cards,
receipt (PDF + WhatsApp), statement, reports (Collection, Overdue, Lent, Interest, Penalty,
Expected: a "Purpose / Vehicle" column in PDF and Excel).

## 4. What could break, and how it is prevented
| Risk | Guard |
|---|---|
| Old loans / old app versions | All fields optional; old loans show "—"; an old app that sends nothing still makes loans |
| Money changing through the new edit | The edit call takes only the 3 fields; a test sends amount / interest along and proves nothing else changes |
| BUG-8 fingerprint (same key + different details = 409) | Purpose / number are part of the loan body: a retry with the same details still replays; changing them after a timeout gives the clear 409 — tested |
| Another lender's loan | Same owner checks as every route; added to the isolation sweep (route list test fails until listed) |
| Search slow with many loans | Index on the cleaned number; borrower list adds only a short list of numbers per borrower |
| PDF / Excel layout | Long numbers / details wrap; tests for one page receipt and report columns |

## 5. Steps (each: build → tests → full suites → screenshots → owner check)
| Step | What | Status |
|---|---|---|
| A | Backend: fields + validation, create / preview, `PATCH /loans/:id/asset` with history, search (loans, collections, borrower list numbers), "number pending" filter. Tests | [x] built, 28 new tests, backend 703 pass |
| B | App: Give loan (purpose chips + vehicle / chassis number + details, "add later"), loan page (show + Edit + history), cards with "Number pending · N days", borrower list search, "Number pending" filter + Home count. Tests + screenshots | [x] built, 13 new tests, app 346 pass, screenshots checked |
| C | PDFs and Excel: receipt (purpose, vehicle / chassis or "pending", mobile numbers in every part), statement, reports. Tests + sample files checked | [x] built, tests added, sample receipt PDF checked |
| D | README, tracker, phone checklist, deploy note | [x] README done; phone checklist below |

## 6. Questions for the owner
- **Q1** Purpose list: E-rickshaw, Battery, Two-wheeler, Self finance, Business, Mobile / electronics,
  Other — add or remove any?
- **Q2** For an e-rickshaw, is the vehicle number enough, or also chassis / motor / battery serial
  numbers (as separate searchable fields)?
- **Q3** Same vehicle number on two open loans: warn and allow (recommended), or block?
- **Q4** Should the borrower see purpose / number on the receipt and statement (recommended: yes)?

## 7. Decisions
| Date | Who | Decision |
|---|---|---|
| 11 Dec 2026 | owner | Q1: purpose list as proposed (E-rickshaw, Battery, Two-wheeler, Self finance, Business, Mobile / electronics, Other) |
| 11 Dec 2026 | owner | Q2: vehicle number and chassis number, both searchable |
| 11 Dec 2026 | owner | Q3: same number on two open loans → warning, lender may go on |
| 11 Dec 2026 | owner | Q4: purpose / numbers on receipt and statement; receipt shows mobile numbers in every part |
| 11 Dec 2026 | owner | The vehicle number often comes 1–2 months after the loan: "Number pending" flow, no dummy numbers |
| 11 Dec 2026 | owner | If the number is never added, nothing may break: the loan, payments, settle, statement and every PDF still work and show purpose, mobile numbers, dates, amount given, interest and what is left — only the number reads "pending" |

## 9. Phone checklist (test account, after deploy)
1. Give loan → choose E-rickshaw, leave the vehicle number empty → review shows "Vehicle number: Add later"; save.
2. The loan card says "E-rickshaw · Number pending · 0 days"; Home shows "1 vehicle number pending"; Loans → Number pending tab lists it.
3. Collect a payment on it → receipt: Loan for E-rickshaw, Vehicle no. Pending, both mobiles, amount, what is left.
4. Loan page → Add number → type it → Save → card shows the number; Changes (1) shows pending → number; the pending count goes down.
5. Search the number (a part, with spaces) in Borrowers, Loans and Collections → found.
6. Give another loan with the same number → warning, the loan is still saved.
7. Statement and reports (Collection, Overdue …) PDF / Excel → "For" column shows purpose and number (or No. pending).
8. An old loan (no purpose) → Add purpose / vehicle number works; its receipts show no vehicle line.

## 8. Log
- 11 Dec 2026: Step D: phone checklist written; README already updated in Steps A and C.
- 11 Dec 2026: **Step C built.** Receipt (PDF + WhatsApp text): "Loan for", "Vehicle no." (or "Pending" for a vehicle loan without one — never a made-up number), "Chassis no."; a mobile number in every part (lender name + mobile at the top, borrower + mobile, "Questions? Call <lender>: <mobile>" at the bottom). Statement: the same lines + details in each loan's facts; text header has the lender mobile. Reports: backend rows of Collection, Lent, Overdue, Expected, Interest and Penalty carry `purpose`, `purposeOther`, `vehicleNumber`; app tables (PDF + Excel) get a "For" column after "Loan" ("E-rickshaw · UP 32 AB 1234" / "E-rickshaw · No. pending" / empty for older loans); Expected and Overdue turned landscape for the extra column. Found and fixed by the new test: the Expected report's total row had one cell too few after the new column (its totals would have shifted one column left in the PDF / Excel). Old report tests moved to the new column letters. Owner's condition checked: a loan whose number never comes still prints purpose, both mobiles, date, amount (and in words), interest / principal, what is left and late — only the number says Pending (`loan_purpose_docs_test.dart`, 8 tests; backend `loan_asset.test.js` +1 for report rows). Backend 704, app 354, all pass; sample receipt PDF checked by eye.
- 11 Dec 2026: **Step B built.** App: `loan_asset.dart` (LoanPurpose with labels / vehicle flag, LoanAsset, history, warnings, cleanNumber); LoanPreview gets purpose, purposeOther, asset, numberPending, assetHistory, warnings + purposeLabel / purposeLine / numberPendingText (days since the loan) / matchesNumber; LoanDraft sends purpose / purposeOther / asset only when given and checks numbers like the server (`assetProblem`, also blocks the preview). Give loan step 1: new section "What is the loan for?" (`LoanPurposeFields`: chips, Other text, vehicle / chassis number, details; vehicle loans say "Not got it yet? Leave empty, add it later."). Review: "What for" card ("Add later" for a vehicle loan without number) and the server's same-number warnings. Loan page: header line "E-rickshaw · UP 32 AB 1234", `LoanPurposeCard` (orange "Number pending · N days" + Add number, Edit, Changes history; "Add purpose / vehicle number" on older loans) and `AssetEditSheet` (sends only changed fields, emptied = remove, button pinned above the keyboard, same-number warning in a snackbar). Loan cards: purpose line, orange when pending. Loans tab: "Number pending" tab with count (list filtered by the server), search hint mentions vehicle no. Home: "N vehicle numbers pending" banner → Loans tab filtered. Borrower list: search by vehicle / chassis number (numbers come with the list). Repository: `updateAsset`, `numberPendingCount`, `listLoans(numberPending)`, warnings attached to loans. Found and fixed while testing: the history tile inside a coloured box hid its tap ripple (card is now a Material); the vehicle helper text was cut off (shorter). Tests (`loan_purpose_test.dart`, 13): models (pending text / days, number matching, old loans, Other / history / warnings), draft body and number checks, borrower search by number, HTTP (PATCH, numberPending filter / count, warnings kept), chips widget, loan card + page + Add number saves only the number, bad number stopped / no change = no call, old loan offers Add, Number pending tab + search by number, Home banner opens the filtered list. App 333 → 346, analyze clean. Screenshots checked (form, pending card, card with numbers, list, edit sheet).
- 11 Dec 2026: **Step A built.** `loan.asset.js` (purposes, cleaned / shown numbers, create fields, PATCH schema, pending filter, number search, warnings, patch + history); loan model `purpose`, `purposeOther`, `asset {vehicleNumber, vehicleKey, chassisNumber, chassisKey, details}`, `assetHistory`, indexes on the two keys; every loan answer has `purpose`, `purposeOther`, `asset`, `numberPending`; GET /loans/:id adds `assetHistory`; preview and create return `warnings`; `PATCH /loans/:loanId/asset`; GET /loans `numberPending=true` and number search; /loans/counts `numberPending`; dashboard `numberPending`; borrower list `vehicleNumbers[]` and search by number; Collections search by number. Isolation sweep caught the new route at once (added to its list). Tests (`loan_asset.test.js`, 28): cleaning, create with / without, Other text, 7 bad inputs, BUG-8 retry with numbers, pending list / counts / Home, **a loan that never gets a number works through payment, penalty, collections, statement and settle**, preview warning, PATCH adds number with history and money unchanged even when money fields are sent, change / clear / no-op, old loan / closed / cancelled, bad PATCH inputs, other lender 404, warnings (create / preview / edit; none for closed or other lender), search in loans / collections / borrowers by any part and spacing, cancelled not searched, 1-letter search ignored. Backend 675 → 703, all pass. README updated.
- 11 Dec 2026: owner answered Q1–Q4, added: mobile numbers in every part of the receipt; number comes 1–2 months later. Plan updated.
- 11 Dec 2026: requirement received; current code read; plan written; Q1–Q4 sent to owner.
