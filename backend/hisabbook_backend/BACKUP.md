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
- Old files are removed automatically: the **newest 14** and the **newest of each of the last
  12 months** are kept (about 26 files at most).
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

## Size (measured, 17 Dec 2026)

50 borrowers with an address, 50 loans of 12 monthly EMIs and 200 payments: **327 KB** in the
database (a loan with its 12 EMIs is about 3.7 KB) and a backup of **16.8 KB**, made in a quarter
of a second. So about 0.3 KB of backup per loan with its borrower and payments: 5,000 loans make
a backup of roughly 2 MB, and the ~26 files kept stay well under 100 MB. The tests check that a
backup is less than half the size of its plain text.
