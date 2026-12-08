# Full test plan — module by module

Status: **All 13 modules tested; 18 bugs found — 17 fixed with tests, BUG-2 (Forgot password) moved to the next phase by the owner. Next: phone checks with the lists below, then deploy**

Rules: tests run on a throwaway test database / fake server, never production. A bug found is
reported to the owner first and fixed only after an okay, with a test. Bug tests stay in the
suite marked `skip` (with the bug number) until fixed.

| # | Module | Backend | App | Phone list | Bugs |
|---|---|---|---|---|---|
| 1 | Login / account | +46 (`auth_more.test.js`) | +27 (`auth_flow_test.dart` 22, `auth_test.dart` +5), 1 skipped (BUG-2) | below | BUG-1 fixed, BUG-3 fixed, BUG-2 next phase |
| 2 | Borrowers | +39 (`borrower_more.test.js`) | +12 (`borrowers_more_test.dart`) | below | BUG-4, 5, 6, 7 fixed |
| 3 | Give loan | +27 (`loan_create_more.test.js`) | +1 (`loan_create_test.dart`: LOAN_ALREADY_SAVED message, key kept) | below | BUG-8, BUG-9 fixed |
| 4 | Loan detail | +11 (`loan_view_more.test.js`) | +2 (`loans_tab_test.dart`) | below | BUG-11 fixed |
| 5 | Collect payment | +22 (`payment_more.test.js`) | +2 (`loan_payment_test.dart`) | below | BUG-12 fixed |
| 6 | Penalty | +16 (`penalty_more.test.js`) | +2 (`penalty_dialog_test.dart`), +1 check (`loan_penalty_test.dart`) | below | BUG-13, BUG-14 fixed |
| 7 | Settle / cancel | +8 (`settle_cancel_more.test.js`) | +1 (`loan_settle_cancel_test.dart`) | below | BUG-15 fixed |
| 8 | Receipt | +3 (`receipt.test.js`) | +4 (`receipt_test.dart`) | below | BUG-16 fixed |
| 9 | Statement | +4 (`statement_share.test.js`) | none new (existing 11 cover models, PDF over pages, share sheet, errors) | below | none |
| 10 | Collections | +5 (`collections.test.js`) | none new (existing 15 cover tabs, Home tile, day chips, search, errors, paging, reload after a loan) | below | none |
| 11 | Home + Graphs | +4 (`dashboard.test.js`) | +3 (`home_refresh_test.dart`) | below | BUG-17 fixed |
| 12 | Reports | +7 (`reports_agree.test.js`) | none new (existing: Profit, PAR, PDF, Excel, interest / penalty, refresh on the tab) | below | none |
| 13 | Whole app (isolation, money rules, dates, network, back) | +11 (`isolation_sweep.test.js` 3, `dates_india.test.js` 8) | +7 (`offline_sweep_test.dart`) | below | BUG-18 fixed |

## Bugs
| No | Module | What | How it shows | Proposed fix | Status |
|---|---|---|---|---|---|
| BUG-1 | 1 | App logs the user out when refreshing the session fails for any reason (no internet, server down / 500, rate limit 429), not only when the server refuses it | Weak internet at the moment the 15-min token expires → thrown to the login page, must type password again | Log out only when /auth/refresh answers 401 / 403; otherwise keep the session and show the usual "Cannot reach the server" error. Also: /auth/refresh shares the strict login limit (20 per 15 min per IP) — give refresh its own, higher limit | **fixed 7 Dec 2026** — `dio_client.dart`: refresh result is done / refused (401, 403, no token, answer without token → log out) / failed for now (keeps the session, shows that error, next try works). Backend: `refreshLimiter` 300 per 15 min, login keeps 20 |
| BUG-2 | 1 | "Forgot password?" on the login page does nothing | Tap → nothing happens | No reset exists on the server. Option A (small): show a message how to get help. Option B (bigger): reset by OTP on SMS (needs an SMS provider, costs money) | **next phase** (owner, 7 Dec 2026); test stays skipped |
| BUG-3 | 1 | Register page: "Already have an account? Login" is a single Row and overflows on a normal phone with larger text | Yellow-black stripe / text cut at the bottom of Create account when phone font is large | Use a Wrap, same as the login page | **fixed 7 Dec 2026** — test "fits a normal phone" runs on a 392 dp phone |
| BUG-4 | 2 | Server: an Aadhaar with a letter in it ("23456789012A") crashes the check-digit code → 500 "Something went wrong" instead of 400. Add, edit and restore. The app's own check already blocks letters, so the phone app does not hit it | Only from a broken / other client, or if the app check is ever loosened | Check "digits only" before the check-digit step (stop at the first failed rule) | **fixed 7 Dec 2026** — `verhoeffValid` returns false for anything not digits; tests for add and edit |
| BUG-5 | 2 | Delete borrower and a new loan for them at the same moment: delete sees "no loans", the loan is made, then the borrower is erased (or hidden). The loan is left without its borrower | Two phones on one account, or a slow network with a double action. Rare, but the money record is then broken | The loan and the delete both "stamp" the borrower record: a new loan only goes in if the borrower is still there, and delete only goes through if no loan was stamped since it checked (else "A loan was just added, try again") | **fixed 7 Dec 2026** — borrower gets `loanSeq` (+1 per loan made); a new loan stamps it right after it is saved and is taken back (404) if the borrower is no longer live; delete erases / hides only if `loanSeq` is unchanged since its check, else 409 `BORROWER_CHANGED` "A loan was just added for X. Check and try again.". Older borrowers without the field work. Tests: both races 10× each (suite run 3 times), plus exact tests for each side |
| BUG-6 | 2 | Borrowers tab loads once when the app opens. After giving a loan or taking a payment from Home / Collections, it keeps showing old "active loans / still due" until pulled down | Every day: collect a payment, open Borrowers → old amount | Reload the list quietly each time the Borrowers tab is opened (keep the list on screen while it loads) | **fixed 7 Dec 2026** — opening the Borrowers tab refreshes the list quietly (`BorrowersCubit.refresh`): list stays on screen, a failure keeps it |
| BUG-7 | 2 | Borrower profile: if the first load fails (removed on another phone, no internet) nothing is shown — the old list copy stays as if all is fine | Open a borrower with no internet → looks normal, history empty, no message | Show the error (and Try again) when the first load fails; if the server says "not found", say so and go back to the list | **fixed 7 Dec 2026** — first-load error shown with "Try again"; "not found" closes the profile, removes them from the list and says "X is no longer in your list (removed on another phone)." |
| BUG-8 | 3 | Same Idempotency-Key with different loan details is answered with the OLD loan. The app keeps one key for the whole form (right: it stops double loans), so: Save → timeout but saved → lender changes amount or borrower → Save → server says "saved" and shows the first loan | Weak network at Save, then a change. The lender believes the new amount was given | Server keeps a fingerprint of the loan details with the key: same details → same loan (as now); different details → 409 `LOAN_ALREADY_SAVED` "Loan-N for ₹X was already saved a moment ago. Check Loans before adding again." App shows that message (and keeps the key, so no double loan) | **fixed 8 Dec 2026** — `idempotencyFingerprint` (sha256 of the checked body) saved with the loan; replay only when it matches, else 409 `LOAN_ALREADY_SAVED` with loanId / loanNumber; loans saved before (no fingerprint) replay as before. Tests: other amount, other borrower, key order, old loans, two taps at once with different details |
| BUG-9 | 3 | Monthly kishte of a loan given on the 29th, 30th or 31st drift: given 31 Jan → 28 Feb, 28 Mar, 28 Apr … (should be 28 Feb, 31 Mar, 30 Apr, 31 May). The day of the first (shortened) kisht is used for all later ones | Every loan given on the 29th–31st of a month whose next month is shorter (mostly late January): all kishte 1–3 days early, so they turn late early too | Keep the day of the loan date (or of a first date chosen by hand) for every month; only new loans change (saved schedules stay as they are) | **fixed 8 Dec 2026** — `dueDates`: monthly dates anchored on the loan date's day (auto first date) or the hand-chosen first date's day. Tests: given 31 / 30 / 29 Jan, a hand-chosen first date, the old 31 Dec case |
| BUG-10 | 7 (found during 3) | A cancelled loan's "cancelled on" date is the UTC day, not the India day: cancel between 00:00 and 05:30 IST and it shows yesterday. Found because the cancel test failed at 5 am on 8 Dec | Any loan cancelled late at night / early morning shows the previous day | Turn the time into the India date (Asia/Kolkata) when showing it; check other "now" stamps the same way in Module 13 | **fixed 8 Dec 2026** — `indiaDate()` in `loan.validation.js` (Asia/Kolkata); `cancelledAt` shown with it. Checked: `closedAt` and `lastPaymentOn` are always made from an India date, so they were right. Tests: 2 am, 11:59 pm and midnight India time |
| BUG-11 | 4 | Loans tab loads when the app opens and again only after a loan is opened from it. A payment taken from Home / Collections (or a kisht turning late overnight) leaves its progress, "late" and tab counts old until pulled down. Same kind as BUG-6 | Every day: collect from Home, open Loans → old numbers | Same fix as BUG-6: refresh quietly each time the Loans tab is opened (list stays on screen; a failure keeps it) | **fixed 8 Dec 2026** — `LoansListCubit.refresh` (list + counts, no loading screen, failure keeps the list), called when the Loans tab is opened |
| BUG-12 | 5 | Same as BUG-8, for payments: the server finds an earlier payment by the Idempotency-Key only, without checking the loan, amount or kisht / penalty. Collect ₹500 → timeout but saved → lender changes to ₹600 → Collect → "saved" with the ₹500 payment. With the same key on another loan it even answers with the other loan's payment (the app makes one key per sheet, so that case is unlikely from the app) | Weak network at Collect, then a change. The lender believes ₹600 was taken; the receipt / WhatsApp would show ₹500 | On a repeat key compare loan, amount, kisht / penalty, date and mode (and settle vs payment): same → the first payment (as now); different → 409 `PAYMENT_ALREADY_SAVED` "₹500 was already saved for this loan a moment ago (receipt R-0007). Check History before collecting again." The app keeps its key and shows the message | **fixed 8 Dec 2026** — `assertSameRequest` in `payment.service.js` before every replay (also the two-at-once path); older payments without a stored purpose count as kisht. Tests: other amount, other loan, mode, date, kisht → penalty, settle discount, old payments, two taps at once with different amounts |
| BUG-13 | 6 | Add / waive penalty has no Idempotency-Key. Save → timeout (but saved) → Save again → the penalty is added twice (the borrower is charged double). A second waive is usually refused ("more than is left"), an add never is | Weak network when adding a penalty | Same as payments: the app sends one key per dialog; the server keeps it on the penalty entry — same key + same details → the first change (no second add), other details → 409 | **fixed 8 Dec 2026** — POST /penalties reads an optional Idempotency-Key, stored on the penalty entry; `penaltyReplay` (same loan / add-waive / amount / kisht → 200 "Already saved", else 409 `PENALTY_ALREADY_SAVED`), also on the two-at-once path. App: one key per penalty dialog, sent as a header. Tests: add twice, other amount, waive twice, 3 taps at once, no key, short key; dialog retry keeps the key |
| BUG-14 | 6 | Penalty waived, then a back-dated payment shows the kisht was paid in time: the automatic penalty goes away but the waive stays counted. Books show total ₹300 = paid 0 + waived ₹100 + left ₹300. What is left (₹300) is right | Penalty report and loan page show a waive bigger than the penalty; totals do not add up | Count a kisht's waive only up to the penalty that is still there (total − paid) everywhere totals are shown; the waive entry stays in the history | **fixed 8 Dec 2026** — `kishtPenaltyWaivedPaise` (waive capped at penalty − paid) used for the loan totals and each kisht line; reports and statements read those. Test: waive then back-dated payment balances |
| BUG-15 | 7 | Settle sheet: on a small phone (320 × 568) with the keyboard open, the "Collect … and close loan" button is far below the fold (bottom at 908 px, keyboard starts at 318 px). The Collect sheet was fixed for this earlier; the Settle sheet was left on the pending list | Small phones: must close the keyboard and scroll to find the button | Pin the button at the bottom of the Settle sheet above the keyboard, same as the Collect sheet | **fixed 8 Dec 2026** — `settle_sheet.dart`: form in a Flexible scroll, error + button in a pinned bottom bar (same as the Collect sheet). Test: 320 × 568 with the keyboard, button above the keyboard and settles |
| BUG-16 | 8 | Amount in words: one paisa is written "One paise" (₹0.01 → "One paise only", ₹5.01 → "Five rupees and one paise only") | Only when the paise part is exactly 1; the receipt is a paper the borrower keeps | Write "paisa" for 1 and "paise" otherwise | **fixed 8 Dec 2026** — `amount_words.dart`. Test: ₹0.01 and ₹5.01 |
| BUG-17 | 11 | Home shows "Borrowers N · M with loans" under This month. Adding a borrower from the Home tile (or the person+ icon) does not ask Home again, so N stays old until Home is reloaded (tab change or pull down). Same kind as BUG-6 / BUG-11 | Add a borrower from Home → the count does not go up | Reload Home quietly after the Add Borrower page closes with a saved borrower | **fixed 8 Dec 2026** — `BorrowerFormPage.openAdd` returns the saved borrower; Home's tile and person+ icon reload Home when one was saved. Tests: tile, icon, and leaving without saving (no reload) |
| BUG-18 | 13 | Download reports: the Make … and share button is pinned at the bottom, but when making the file fails (no internet, server down) the message is added at the very end of the long list, out of sight. Nothing seems to happen after the tap | Weak internet when making a report | Show the failure message in the pinned bottom bar just above the button (as on the Collect / Settle sheets) | **fixed 8 Dec 2026** — `report_pdf_page.dart`: the reason (button off) or the failure message sits in the pinned bottom bar above the button. Tests: no internet and server down, message on screen |

## Module 1 — what the new tests check
Backend (`tests/auth_more.test.js`, 45):
- mobile typed as "+91 98765 43210", "098765-43210", "91 …", with spaces → saved as 10 digits, login works in any form; same number typed differently is still a duplicate; two sign-ups at the same moment → one 201, one 409, one user
- bad register input (short / blank / long name, 7 or 73-char password, 11-digit or letter mobile, long business name, wrong type) → 400; 8 and 72-char passwords fine; spaces inside a password kept
- role / status sent at register are ignored; name and business name trimmed
- login: missing / empty fields → 400; password case-sensitive; disabled account → 403 (and wrong password on it still only "wrong"); disabled or deleted account → old access and refresh tokens stop
- tokens: alg "none", wrong secret, missing "Bearer", access token used as refresh, garbage → 401; same refresh token twice at once → only one works; 11th phone drops the oldest session; logout with garbage → 200, without token → 400; after logout the access token works until it expires (15 min, by design) but refresh stops
- profile GET / PATCH /users/me: needs login, only own data, trims, cannot change mobile / role / status / password, empty or invalid → 400
- no password hash, sessions or password in any answer; a 500 never shows the stack trace
- rate limit: 21st login try in 15 minutes → 429 with a clear message (even with the right password)

App (`test/auth_flow_test.dart`, 18 + 5 skipped):
- app opens on login when nothing saved, on Home when a session is saved; unreadable saved data → login, phone cleared
- login: empty form messages and nothing sent; mobile box digits only, max 10; eye button; wrong password → message, no session, no refresh call; 429 message; right password → Home and Back does not return to login
- register: opens and returns; empty form messages; passwords not matching; number already registered; success → Home, business name trimmed
- session: token expired + refresh works → user notices nothing; refresh refused → login page, phone cleared
- logout: Cancel keeps you in; Logout → server told, phone cleared, login page, Back does not return

## Module 1 — phone checklist (test account, not real data)
1. Open the app fresh → login page. Log in with a wrong password → "Mobile number or password is wrong".
2. Log in right → Home. Press Back → app closes (does not show login).
3. Close and reopen the app → straight to Home.
4. Create account with an already used number → "This mobile number is already registered".
5. Create account with phone font set to largest → check the bottom line (BUG-3).
6. Account → Logout → Cancel (stays) → Logout again → login page; Back does not return to Home.
7. Leave the app open 20 minutes, then pull to refresh on Home with internet ON → still logged in.
8. Same as 7 with internet OFF → "Cannot reach the server", still logged in; internet ON + pull again → works (BUG-1 fix).
9. "Forgot password?" still does nothing — known, next phase (BUG-2).

## Module 2 — what the new tests check
Backend (`tests/borrower_more.test.js`, 31 + 4 skipped):
- 16 bad inputs (name, mobile, Aadhaar length / first digit / check digit, PAN, pincode, long address / notes, confirmNew type) → 400 and nothing saved; PAN and Aadhaar typed with spaces / dashes / small letters are cleaned
- Hindi names and villages saved as typed and searchable; two borrowers may share a mobile (family); Aadhaar of an active borrower → 409; script-looking names stored as plain text; search text with $ { . * [ never becomes a database query
- loan summary (active count, still due, closed left out, past loans) same on list and profile; empty search, bad limit / cursor / status → 400; another lender's id as cursor shows nothing of theirs
- another lender gets 404 on profile, loans, statement, edit, delete, restore — and nothing changes
- history keeps the newest 50; edit with bad values changes nothing; ownerId / archivedAt / history in an edit are ignored; address can be removed
- a cancelled loan still counts as "had a loan" (hidden, not erased); delete twice → 404
- skipped until fixed: Aadhaar with letters (BUG-4), delete racing a new loan (BUG-5)

App (`test/borrowers_more_test.dart`, 8 + 2 skipped):
- search by name in any case, part of a mobile, village, Hindi; no match + Clear search; server down + Try again
- add: server error keeps what was typed and Save works again; Save tapped twice → one borrower; half-filled form asks before leaving, Keep editing stays; an empty form closes without asking
- app blocks letters in Aadhaar before sending
- skipped until fixed: fresh numbers on the Borrowers tab (BUG-6), profile first-load error (BUG-7)

## Module 2 — phone checklist (test account)
1. Add a borrower with only name + mobile → appears on top of the list.
2. Add with Aadhaar / PAN typed with spaces and small letters → saved cleaned.
3. Add a second borrower with the same Aadhaar → clear message, not added.
4. Search: part of a name, last 4 digits of a mobile, a village, a Hindi name.
5. Fill half the add form, press Back → "Discard borrower?"; Keep editing keeps the text.
6. Edit a borrower, change the mobile → history on the profile shows old → new.
7. Delete a borrower with an active loan → told to settle first; with no loans → removed; with only closed loans → hidden, UNDO brings back; Deleted borrowers → Restore.
8. Collect a payment from Home, then open Borrowers → the new amount shows (BUG-6 fix).
9. Turn internet off, open a borrower → red message with "Try again" (BUG-7 fix). Delete a borrower on phone A, open them on phone B → back to the list with a message.

## Module 3 — what the new tests check
Backend (`tests/loan_create_more.test.js`, 23 + 4 skipped):
- 30 random loans (EMI daily / weekly / monthly and one-time; rate on loan / year / month / week or a fixed amount; upfront interest; charges cut or separate; month-end dates): preview = saved loan; kisht principal parts add up to the loan exactly (paise); kisht totals = installments total; kisht interest + upfront = interest total; no zero kisht; dates after the loan date and in order; in hand = loan − upfront − charges cut; one ledger entry of the payout
- ₹1 in 2 kishte = 0.50 + 0.50; ₹0.01 in 2 → clear 400; ₹10 crore × 240 months × 5% exact; just over ₹10 crore → 400; 0% interest allowed
- 14 bad inputs (100% charge, upfront = loan, upfront + charges > loan, same charge twice, 11 charges, due / first kisht on the loan date, 241 monthly, 2.5 kishte, long note, bad / long loan number, amount as text, negative) → 400 with nothing saved and nothing in the ledger
- daily repeated weekdays cleaned; weekdays on a monthly loan ignored; a loan dated years back accepted and late at once
- typed loan number trimmed; same number allowed for another lender; 5 loans at once get 5 different numbers
- skipped until fixed: month-end drift (BUG-9, 3 cases), retry with changed details (BUG-8)

Observation (not a bug yet): a new loan and its ledger entry are two separate writes; if the database failed exactly between them, the loan would have no money-out entry. Very rare; can be closed later with a database transaction.

## Module 3 — phone checklist (test account)
1. Give an EMI loan: amount, rate on the loan, 12 monthly → review shows kisht, total, in hand; save → loan opens.
2. Same with a processing fee cut and with upfront interest → "in hand" goes down by exactly those.
3. One-time loan with a due date → one kisht on that date.
4. Daily loan skipping Sunday → no kisht on Sundays.
5. Give a loan dated 31 Jan (or 30 / 29) monthly → look at the dates (BUG-9).
6. Turn internet off right after tapping Save, turn it on, change the amount, Save again (BUG-8).
7. Type a loan number already used → clear message, change it on step 1, save works.

## Module 4 — what the new tests check
Backend (`tests/loan_view_more.test.js`, 11):
- part payment of the oldest late kisht: stays late with the smaller amount, days late still from kisht 1, paid / % / kishte left right
- clearing the late kishte → not late, next is kisht 3; paying all → closed today, 100%, nothing next, counts move to closed; 99.9% paid shows 99% and stays open
- a deleted borrower's loan still opens and lists with the name
- another lender: 404 on loan, history and payment; never in my search, borrower filter, counts; nothing paid on their loan
- search by loan number (any case), last 4 digits of the mobile, name; counts equal walking every page of active / closed / cancelled
- bad list inputs → 400; bad asOf → 400; far-future asOf works; a loan with missing optional fields still opens

App: existing `loan_view_test.dart` (21) already covers list, tabs, counts, search, paging, errors, details and kisht breakup. New: `loans_tab_test.dart` (BUG-11, skipped until fixed).

Observation (API only, the app never sends it): GET /loans/:id?asOf=<past date> still counts payments made after that date. Fine for "today"; would matter only if a "balance on date X" screen is built.

## Module 4 — phone checklist (test account)
1. Loans tab: Active / Closed counts match the lists; search by loan number and by mobile.
2. Open a late loan: late count, amount, days late; tap a kisht → its breakup.
3. Pay part of a late kisht → still late with the smaller amount.
4. Pay everything → loan moves to Closed, 100%.
5. Collect from Home, then open the Loans tab → new numbers show (BUG-11 fix).

## Module 5 — what the new tests check
Backend (`tests/payment_more.test.js`, 14 + 2 skipped):
- 40 random steps of payments (any amount up to what is left) and undos of the latest: after every step kisht paid + kishte left = installments total (paise exact), paidTotal = kisht paid = live payments in the ledger, no kisht below 0 or above its total, closed exactly when nothing is left, % never above 100
- 9 bad inputs (3 decimals, 0, negative, text amount, unknown mode / purpose, impossible / future date, long note) → 400 and nothing saved; a cancelled loan takes no payment; a payment on the loan date is fine, the day before is refused; a note is trimmed and shown with the mode in the history
- same key + same details still returns the first payment
- skipped until fixed: same key with another amount, same key on another loan (BUG-12)

App (`test/loan_payment_test.dart`, +2): Collect tapped twice at once sends once; a changed amount after a failed try keeps the key and shows the server message.

## Module 5 — phone checklist (test account)
1. Collect the late amount in cash → split shown, receipt, history entry; loan numbers go down.
2. Collect a part of a kisht → kisht still late with the smaller amount.
3. Collect more than is due → clear message, Collect stays off.
4. UPI with a note → note shows in history.
5. Back-dated payment (before the last payment) → refused; on or after → saved.
6. Undo the latest payment with a reason → loan back exactly; an older one cannot be undone.
7. Collect with internet off at the moment of tapping, then change the amount and Collect again → "₹… was already saved … Check History" (BUG-12 fix).

## Module 6 — what the new tests check
Backend (`tests/penalty_more.test.js`, 11 + 2 skipped):
- 40 random steps of kisht payments, penalty payments, adds, waives and undos: after every step penalty total = paid + waived + left, no kisht penalty below 0, total due = kishte left + penalty left + charges, closed exactly at 0
- 8 bad inputs (no kisht, kisht 99 / 0, amount 0, unknown action, short reason, waive more than left, waive with no penalty) → refused and nothing changes; a cancelled loan takes no penalty change; paying more penalty than is left → 400 naming the amount left
- skipped until fixed: retried add (BUG-13), waive then back-dated payment (BUG-14)

App (`test/penalty_dialog_test.dart`, 1): Save tapped twice quickly sends one change (the button turns off at once).

## Module 6 — phone checklist (test account)
1. A late kisht shows its penalty on its own line; inside the grace days no penalty.
2. Collect only penalty, a part of it → the rest stays; kishte unchanged.
3. Add ₹50 penalty to a kisht with a reason → shows in history.
4. Waive part of a penalty → left goes down; waive more than left → refused.
5. All kishte paid, penalty left → loan stays open; pay or waive the rest → closed.
6. Add a penalty with internet off at the moment of tapping, then Save again → added once (BUG-13 fix).

## Module 7 — what the new tests check
Backend (`tests/settle_cancel_more.test.js`, 8; race tests run 3 times):
- quote parts add up to the total; settling with no discount and with the most takes exactly quote − discount; after it: closed today, nothing left, interest waived = discount
- only penalty left: quote = penalty, no discount allowed, settling takes just the penalty and closes
- upfront interest loan: nothing left to let go
- dates: future → 400, before the last payment → 400, a back date after it works and is kept
- settle and a payment at the same moment: never more than was owed; what is left = owed − taken
- cancel and a payment at the same moment (5 times): never "cancelled with money paid"
- a cancelled loan leaves the borrower and dashboard totals; history keeps money given + cancel with the reason

App: existing `loan_settle_cancel_test.dart` covers settle, discount limit, cancel, refused cancel, Cancelled tab. New: small-phone Settle button (BUG-15, skipped until fixed).

## Module 7 — phone checklist (test account)
1. Settle a loan with no discount → closes; receipt shows the amount.
2. Settle with all interest let go → closes; interest shows as waived.
3. A loan with only penalty left → Settle asks only the penalty.
4. Undo a settlement → loan back exactly.
5. Cancel a loan with no payments → shown as Cancelled, gone from totals; with a payment → told to undo first.
6. On a small phone, open Settle and the keyboard → the button stays above the keyboard (BUG-15 fix).

## Module 8 — what the new tests check
Backend (`tests/receipt.test.js`, +3): after R-9999 comes R-10000 then R-10001; 6 payments with undos in between all keep their own numbers R-0001…R-0006; the balance on the receipt equals the loan right after the payment (kishte left, penalty left, total, closed).

App (`test/receipt_test.dart`, +3 + 1 skipped): amount in words for 15 edge amounts (paise only, 10.10, 100.05, 999 / 1,000, 99,999 / 1 lakh, 10 lakh, 99,99,999.99, 1 crore, 1,01,01,101, 30 crore, 1,234.56, 0.1 + 0.2); one payment over 60 kishte still makes a PDF; very long lender / borrower names stay on one A5 page; skipped until fixed: "one paisa" (BUG-16).

## Module 8 — phone checklist (test account)
1. Collect → Share receipt → PDF opens, one page, receipt number, amount in words, balance after.
2. WhatsApp text → every line readable.
3. Undo that payment → its receipt from History says CANCELLED.
4. A big payment covering many daily kishte → receipt still opens.

## Module 9 — what the new tests check
Backend (`tests/statement_share.test.js`, +4): a busy loan (charges, kisht, penalty, an undone payment): received leaves out the undone one and = interest + principal + penalty + charges; received principal / interest / penalty = the loan's principal paid / interest paid / penalty paid; total left = kishte + penalty + charges; the undone payment shows as undone with no reversal row. Upfront interest counts as interest paid. Borrower statement over three loans with odd paise (one cancelled, left out): every total = the sum of its loans. Bad scope → 400; a cancelled loan still has its own statement.

Checked: the statement shared with the borrower never prints the lender's notes or undo / waive reasons (only "(undone)").

## Module 9 — phone checklist (test account)
1. Loan ⋮ → Share statement → PDF: loan facts, every payment, received, left.
2. Borrower → statement: all loans; "Open only" leaves closed ones out; cancelled never shows.
3. A loan with an undone payment → it shows "(undone)", totals leave it out.

## Module 10 — what the new tests check
Backend (`tests/collections.test.js`, +5) on a book of 4 loans (late, due today, coming up, penalty, pending charges):
- each view's summary = the sum of every page (count and amount)
- collect now = late + due today + pending charges (never penalty, never coming up)
- Home (dashboard) shows exactly the Collections numbers: late, due today, coming up, collected today
- coming up in 3 days: day 3 in, day 4 out, today never "coming up"
- collected today: kisht, penalty and settle payments dated today; not back-dated or undone ones

Observation (not a bug): every Collections call reads all open loans of the lender and filters in the server. Fine for hundreds of loans; for thousands it would need filtering in the database.

## Module 10 — phone checklist (test account)
1. Collections → Today: total and "collected today"; Late: most days late first; Coming up: 3 / 7 / 15 days change the list.
2. Home numbers (late, due today, this week) = Collections numbers.
3. Collect from a card → it leaves Late / Today; "collected today" goes up.
4. Search by name, mobile, loan number.

## Module 11 — what the new tests check
Backend (`tests/dashboard.test.js`, +4) on a busy month (upfront interest and a charge cut at payout, a separate charge, kisht payments, a settle):
- Home "collected this month" = the Graphs pie total (amount and number of payments)
- Profit report this month = the pie's profit + what was cut at payout (upfront interest + charges cut) — the two screens explain each other
- loan book = the sum of every open loan's total due; principal + interest part = total; deleted borrowers not counted; "with loans" counts each borrower once
- a cancelled loan in recent loans says cancelled, owes 0, is out of the loan book and out of "given this month"

App: existing `dashboard_test.dart` (10) and `graphs_test.dart` (9) cover Home numbers, tiles, badges, errors, Graphs page; Home reloads after Collections and a new loan. New: `home_refresh_test.dart` (BUG-17, skipped until fixed).

## Module 11 — phone checklist (test account)
1. Home numbers after a payment → loan book down, collected today / this month up.
2. Graphs → this month: pie total = Home "collected this month".
3. Profit report this month = pie profit + upfront interest / charges cut this month.
4. Add a borrower from the Home tile, come back → the borrower count goes up (BUG-17 fix).

## Module 12 — what the new tests check
Backend (`tests/reports_agree.test.js`, 7) on one busy book (loans given this month with a charge cut, upfront interest, a separate charge; late kishte with penalty; part, penalty and bank / UPI payments; a waive; a settle with discount; a cancel; an undo):
- Collection report this month = Home "collected this month" = Graphs pie (amount and count); principal + interest + penalty + charges = amount; the modes add up to the amount; the undone payment is left out
- Lent report = Home "given this month"; cancelled loan left out; on every row loan − charges cut − upfront interest = money handed over
- Overdue report = Collections late list = Home late amount
- PAR: loan book = Home loan book; buckets cover every open loan and add up to the book; PAR 1+ ≥ 30+ ≥ 90+, never above 100%
- Interest and penalty reports (open and all): every row total = paid + waived + left; totals = sum of rows; cancelled never; each loan's interest row = the loan screen's interest summary
- Expected repayments: due − paid = left on every row and in the totals
- Profit: this year's bar in the year view = the sum of its month bars

## Module 12 — phone checklist (test account)
1. Download reports → Collection, this month → PDF and Excel totals = Home "collected this month".
2. Lent → total = Home "given this month".
3. Overdue → total = Collections Late.
4. PAR tab: loan book = Home loan book.
5. Interest / Penalty (by customer): Open loans and All loans.
6. Profit: month view and year view agree.

## Module 13 — what the new tests check
Backend:
- `isolation_sweep.test.js` (3): the test's list = every route in the code (37; a new route fails it until listed); without login all but register / login / refresh / logout → 401; lender B with lender A's ids → 404 on every route with an id (and on creating a loan for A's borrower), A's names / mobiles / loan number / ids never in any answer, and A's borrowers, loans, ledger and account exactly unchanged afterwards
- `dates_india.test.js` (8): India date of a moment at 11:59:59 pm, midnight, 4:30 am, new year, leap day / no leap day; today = India date of now; a guard that fails if any server file turns "now" into a date with toISOString / getUTC*

Checked by reading: every "today" in the server comes from todayInIndia; moments (delete, history, undo, receipt time) go to the app as full times and the app shows them with toLocal(); dates without time are plain dates.

App (`offline_sweep_test.dart`, 5 + 2 skipped): with no internet and with the server down, Home and every tab show the reason and never crash; Collections and Graphs open and say so; back online, Retry on Home brings the numbers. Skipped until fixed: Download reports failure message out of sight (BUG-18). Back button: existing `navigation_back_test.dart` (8).

## Module 13 — phone checklist (test account)
1. Turn internet off, open each tab and Collections / Graphs → a clear message, no crash; on again → Retry works.
2. Download reports with internet off → the reason shows right above the button (BUG-18 fix).
3. Back on every tab → Home first, then the app closes.
4. Use the app late at night (after 12) → dates are today's.

## Log
- 8 Dec 2026: owner okayed BUG-18; fixed with tests — app 332 (+1 skipped: BUG-2), backend 675. All pass. All 13 modules done.
- 8 Dec 2026: Module 13 done — all 13 modules tested; backend 664 → 675, app 325 → 330 (+2 skipped: BUG-18, checked to really fail).
- 8 Dec 2026: Module 12 done — no new bug; backend 657 → 664, app 325.
- 8 Dec 2026: owner okayed BUG-17; fixed with tests — app 325 (+1 skipped: BUG-2), backend 657. All pass.
- 8 Dec 2026: Module 11 done — backend 653 → 657, app 322 (+1 skipped: BUG-17, checked to really fail).
- 8 Dec 2026: Module 10 done — no new bug; backend 648 → 653, app 322.
- 8 Dec 2026: Module 9 done — no new bug; backend 644 → 648, app 322.
- 8 Dec 2026: owner okayed BUG-16; fixed with a test — app 322 (+1 skipped: BUG-2), backend 644. All pass.
- 8 Dec 2026: Module 8 done — backend 641 → 644, app 318 → 321 (+1 skipped: BUG-16, checked to really fail).
- 8 Dec 2026: owner okayed BUG-15; fixed with a test — app 318 (+1 skipped: BUG-2), backend 641. The long backend tests (many requests) now have a 3-minute limit: once, run right after the app suite on a busy machine, 2 of them passed the 60 s default; 5 runs since (one with both suites at the same time) all pass.
- 8 Dec 2026: Module 7 done — backend 633 → 641, app 317 (+1 skipped: BUG-15, checked to really fail).
- 8 Dec 2026: owner okayed BUG-13, BUG-14; fixed with tests — backend 633, app 317 (+1 skipped: BUG-2). All pass.
- 8 Dec 2026: Module 6 done — backend 617 → 628 (+2 skipped: BUG-13, BUG-14, checked to really fail), app 315 → 316.
- 8 Dec 2026: owner okayed BUG-12; fixed with tests — backend 617, app 315 (+1 skipped: BUG-2). All pass.
- 8 Dec 2026: Module 5 done — backend 595 → 609 (+2 skipped: BUG-12, checked to really fail), app 313 → 315.
- 8 Dec 2026: owner okayed BUG-11; fixed with tests — app 313 (+1 skipped: BUG-2), backend 595. All pass.
- 8 Dec 2026: Module 4 done — backend 584 → 595, app 311 (+1 skipped: BUG-11, checked to really fail).
- 8 Dec 2026: owner okayed BUG-10; fixed with tests — backend 584, app 311 (+1 skipped: BUG-2). All pass at any time of day.
- 8 Dec 2026: owner okayed BUG-8, BUG-9; fixed with tests — backend 580 (+1 failing between 00:00 and 05:30 IST only: BUG-10, pre-existing), app 311. BUG-10 found while running the suite at 5 am.
- 8 Dec 2026: Module 3 done — backend 550 → 573 (+4 skipped: BUG-8, BUG-9), app 310 (no new). Each skipped test was checked to really fail.
- 7 Dec 2026: owner okayed BUG-4…7; all fixed with tests — backend 550, app 310 (+1 skipped: BUG-2). All pass.
- 7 Dec 2026: Module 2 done — backend 511 → 542 (+4 skipped: BUG-4, BUG-5), app 298 → 306 (+2 skipped: BUG-6, BUG-7). Each skipped test was checked to really fail before marking it.
- 7 Dec 2026: owner okayed BUG-1 and BUG-3 fixes; BUG-2 to next phase. Fixed with tests — backend 511, app 298 (+1 skipped: BUG-2). All pass.
- 7 Dec 2026: plan made; Module 1 done — backend 465 → 510, app 271 → 289 (+5 skipped for BUG-1/2/3). All pass.
