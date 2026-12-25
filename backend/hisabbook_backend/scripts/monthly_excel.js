/**
 * The month's Excel, made by the daily backup (owner, 25 Dec 2026): on the last day of a month,
 * right after that night's backup, its readable Excel (one file per account) is written to
 * EXCEL_DIR. If the laptop was off that night, the next backup makes it from the month's last
 * backup instead. A month whose Excel is already there is never made again.
 *
 * Files: <EXCEL_DIR>/akfinance_records_<YYYY-MM-DD_HHmm>_<mobile>.xlsx (the stamp of the backup
 * it was made from). Kept for ever; they are not backups, so prune() never touches them.
 */
const fs = require('fs');
const path = require('path');
const { execFile } = require('child_process');
const { FILE_RE } = require('./backup_lib');
const { addDays } = require('../src/modules/loans/engine');

const EXCEL_RE = /^akfinance_records_(\d{4}-\d{2})-\d{2}_\d{4}_\d+\.xlsx$/;

const isLastDayOfMonth = (ymd) => addDays(ymd, 1).slice(0, 7) !== ymd.slice(0, 7);

/**
 * The backups whose Excel is due, oldest first: the newest backup of each finished month that
 * has no Excel yet. The current month counts as finished on its last day, once that day's
 * backup is made.
 */
function monthsDue(backupNames, excelNames, today) {
  const done = new Set(excelNames.map((n) => n.match(EXCEL_RE)?.[1]).filter(Boolean));
  const newest = new Map();
  for (const n of backupNames.filter((x) => FILE_RE.test(x)).sort()) newest.set(n.match(FILE_RE)[1].slice(0, 7), n);
  const thisMonth = today.slice(0, 7);
  const due = [];
  for (const [month, name] of newest) {
    if (done.has(month)) continue;
    const finished = month < thisMonth
      || (month === thisMonth && isLastDayOfMonth(today) && name.match(FILE_RE)[1] === today);
    if (finished) due.push(name);
  }
  return due;
}

/** `npm run backup-to-excel` in its own process (its temporary database stays apart). */
function runExcel(file, outDir) {
  return new Promise((resolve, reject) => {
    execFile(process.execPath, [path.join(__dirname, 'backup_to_excel.js'), file, '--out', outDir], { timeout: 300000 }, (err, stdout, stderr) =>
      (err ? reject(new Error(`${path.basename(file)}: ${(stderr || err.message).trim()}`)) : resolve(stdout)));
  });
}

/** Makes the due monthly Excel files; returns the files written. */
async function makeMonthlyExcel(backupDir, excelDir, today) {
  fs.mkdirSync(excelDir, { recursive: true });
  const due = monthsDue(fs.readdirSync(backupDir), fs.readdirSync(excelDir), today);
  const made = [];
  for (const name of due) {
    const before = new Set(fs.readdirSync(excelDir));
    await runExcel(path.join(backupDir, name), excelDir);
    made.push(...fs.readdirSync(excelDir).filter((f) => !before.has(f)).map((f) => path.join(excelDir, f)));
  }
  return made;
}

module.exports = { monthsDue, makeMonthlyExcel, isLastDayOfMonth, EXCEL_RE };
