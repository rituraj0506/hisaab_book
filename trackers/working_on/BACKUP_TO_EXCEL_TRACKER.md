# Backup → Excel (disaster recovery) — tracker

Started 25 Dec 2026. Flow: WORKING_WITH_CLAUDE.md.

## 5W + H

| | |
|---|---|
| **What** | `npm run backup-to-excel -- <backup file>` turns a backup file into one readable `.xlsx`: who got how much loan, what was collected on which date, what is still left. |
| **Why** | If the server / database is lost or attacked, the client must still get his full records in a readable form, with exactly the amounts the app showed. |
| **Where** | Backend `scripts/` only. Runs on the laptop. No change to the server, the app or the database. |
| **When** | On demand, when needed (not every day). |
| **Who** | Developer runs it; the client receives the file. Owner signs off. |
| **How (done)** | The Excel's numbers equal the app's (same code: `toLoanResponse`, `transactionView`, `receivedTotals`); tested on test data; full suite passes; one real run checked by the owner. |

## Decisions

- D1 Numbers come from the app's own code, never re-calculated: the file is restored into a
  temporary in-memory database on the laptop and every loan goes through `toLoanResponse`.
- D2 "Left" and "late" are **as of the backup's date** (India day), not the day the Excel is
  made, so they match what the app showed that day. The date is printed on every sheet.
- D3 No new package: a small own `.xlsx` writer (Node's `zlib`), like the app's own writer.
- D4 Never in the Excel: password hashes, login sessions, internal ids.
- D5 The Excel is made only on demand and goes to a local folder, not into Google Drive.
- D6 One Excel per account (owner, 25 Dec 2026): the owner's test account 9988776615 stays in
  the backups but never in the client's file. Long term: test on a separate test database.

## Phase 1 — Excel from a backup (exit gate: owner checks one real Excel against the app)

- [x] 1.1 xlsx writer + tests (opens in Excel, ₹ amounts, dates, several sheets) — `scripts/xlsx_lib.js`
- [x] 1.2 Sheets from a backup + tests (amounts equal the app's statement numbers) — `scripts/backup_excel_lib.js`
- [x] 1.3 `npm run backup-to-excel`, BACKUP.md section, full suite (817/817) — `scripts/backup_to_excel.js`, `tests/backup_excel.test.js` (10)
- [ ] 1.4 Owner: run on the real backup, compare 3 loans with the app
- Sign-off: ____ / ____ / ____

## Phase 2 — keep backups for years + the month's Excel (exit gate: the first month's Excel appears by itself)

- [x] 2.1 Keep the newest 30 + the newest of every month for ever (was 14 + 12 months); test first (failed on the old rule)
- [x] 2.2 Month's Excel made by the daily backup (last day, or the next run if the laptop was off); once per month; own process
- [ ] 2.3 Owner: on 1 Jan 2027 check `AKFinance_excel/monthly` has December's files and `backup.log` has no FAILED line
- Sign-off: ____ / ____ / ____

## Change log

- 25 Dec 2026: tracker created; owner approved the plan (English column names).
- 25 Dec 2026: 1.1–1.3 done. Tests: writer (5) — zip/CRC, ₹ / date formats, escaping, refusals;
  records (5) — every loan row and borrower total equals the borrower statement to the paisa,
  payments split and undone ones left out, "as of" the backup day (checked to fail when the
  Excel used today instead), CLI backup → .xlsx with no password hash / session / Aadhaar.
  First real run: backup 25-12-2026 14:07 → Summary, Borrowers 82, Loans 84, Payments 267,
  EMI schedule 1516; every XML part opens with .NET's zip reader. Excel is not installed on
  the laptop: 1.4 is the owner's check in Excel / Google Sheets.
- 25 Dec 2026: D6 one file per account (+1 test: another account's borrowers, loans, payments
  never get in; CLI names files by mobile, an empty account gets none). Real run: A.K ENTERPRISES
  79 borrowers / 79 loans / 266 payments; test account in its own file.
- 25 Dec 2026: owner chose 30 daily + every month for ever, and a monthly Excel. D7 the
  monthly Excel stays on the laptop (`AKFinance_excel/monthly`), not in Drive (D5); it can be made
  again from the Drive backups at any time. Tests: backup.test.js prune rule rewritten (10 years);
  monthly_excel.test.js (7).
