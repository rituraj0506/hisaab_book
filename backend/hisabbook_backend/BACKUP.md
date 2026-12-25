# Database backup and restore

The live database (MongoDB Atlas, `MONGODB_URI` in `.env`) holds the client's money records.
The Atlas free tier has **no automatic backups**, so these scripts make one small file a day.

## What a backup is

- One file: `akfinance_2026-12-18_2330.backup.json.gz` (India time), gzip-compressed.
- Every collection, every document; ObjectId and Date types kept exactly.
- Users' login sessions are **not** included (secrets, and useless after a restore): after a
  restore everyone logs in again.
- The last line holds the counts, so a cut-off or damaged file is detected and refused.
- Read-only on the database: nothing there is changed.
- Every backup holds the **whole** history (all borrowers, loans and payments so far), not just
  that day's. Older backups are only needed when a mistake is found late.
- Old files are removed automatically: the **newest 30** (every day of the last month) and the
  **newest of every month, for ever** are kept (owner, 25 Dec 2026). About 12 files a year
  after the first month; 10 years ≈ 150 files, well under 50 MB.
- Backup files are in `.gitignore`: they must never go to git.

## Make a backup now

```
cd backend/hisabbook_backend
npm run backup
```

Output: `OK akfinance_… · <documents> · <size> · <seconds>` and the count per collection.
By default the files go to `StudioProjects/AKFinance_backups/` (outside the project). Choose
another folder with `BACKUP_DIR`, e.g. a Google Drive / OneDrive folder so a copy is also off
the laptop:

```
set BACKUP_DIR=G:\My Drive\AKFinance_backups
npm run backup
```

## Every day, automatically (Windows)

Once, in PowerShell from `backend/hisabbook_backend`:

```
powershell -ExecutionPolicy Bypass -File scripts\schedule_backup_windows.ps1
# or, to keep the copies in Google Drive:
powershell -ExecutionPolicy Bypass -File scripts\schedule_backup_windows.ps1 -BackupDir "G:\My Drive\AKFinance_backups"
```

It runs every day at 23:30, or as soon as the laptop is next on if it was off. A command window
flashes for a moment while it runs. Each run adds a line to `backup.log` in the backup folder —
check it now and then (`BACKUP FAILED` means no backup that day).

Run it once right away: `Start-ScheduledTask -TaskName 'AK Finance backup'`.

**The month's Excel, automatically:** on the last day of a month, right after that night's
backup, the task also makes the month's readable Excel (one file per account, see below) in
`StudioProjects/AKFinance_excel/monthly/` (another folder: `EXCEL_DIR`). If the laptop was off
that night, the next backup makes it from the month's last backup. A month is made only once;
the files are kept for ever. A failure shows as `MONTHLY EXCEL FAILED` in `backup.log` and never
undoes that day's backup.
Remove it: `Unregister-ScheduledTask -TaskName 'AK Finance backup'`.

## Restore

Always restore into a **new, empty** database first and check it; never straight over the
live one.

```
npm run restore -- "C:\…\akfinance_2026-12-18_2330.backup.json.gz" --to "mongodb+srv://…/akfinance_restore"
```

- The whole file is checked before anything is written.
- A database that already has documents is refused (add `--force` to empty the backed-up
  collections first).
- The live database (`MONGODB_URI`) is refused unless `--production` is added as well.
- Indexes (unique loan numbers, receipts …) are built afterwards.

To bring the app back on the restored data: point `MONGODB_URI` on Render to the restored
database and redeploy, or restore into the live one with `--force --production` after taking
a fresh backup of it.

## Readable Excel for the client (disaster recovery)

A backup file is for restoring, not for reading (amounts are in paise, dates in UTC). If the
server or the database is ever lost, make a readable Excel from any backup file:

```
cd backend/hisabbook_backend
npm run backup-to-excel -- "G:\My Drive\AK Finance backups\akfinance_2026-12-25_2330.backup.json.gz"
```

Output: **one file per account**, named by its mobile, in `StudioProjects/AKFinance_excel/`, e.g.
`akfinance_records_2026-12-25_2330_8791631418.xlsx` (another folder: add `--out <folder>`).
Give the client only the file with his own mobile: a test account's data is in its own file
and never in his. Accounts with nothing in them get no file. Takes a few seconds; works with
the server and the internet down.

- Sheets: **Summary** (totals), **Borrowers**, **Loans** (given, received, principal /
  interest / penalty left, late), **Payments** (date, receipt, amount, mode, split) and
  **EMI schedule** (every EMI: due date, paid, left, status). Amounts in ₹, dates 25-12-2026.
- The numbers come from the app's own code (the same as the loan screen and statements).
- "Left" and "late" are **as of the backup's day**, printed on the Summary sheet.
- The live database is never touched: the backup is opened in a temporary database in the
  laptop's memory and thrown away.
- Not in the file: passwords, login sessions, Aadhaar / PAN.
- It is made only when needed, not every day. It holds all the client's records in readable
  form: hand it over in person or in the client's own Drive, never by WhatsApp / email, and
  delete your copy afterwards.

## Size (measured, 17 Dec 2026)

50 borrowers with an address, 50 loans of 12 monthly EMIs and 200 payments: **327 KB** in the
database (a loan with its 12 EMIs is about 3.7 KB) and a backup of **16.8 KB**, made in a quarter
of a second. So about 0.3 KB of backup per loan with its borrower and payments: 5,000 loans make
a backup of roughly 2 MB, and the ~26 files kept stay well under 100 MB. The tests check that a
backup is less than half the size of its plain text.
