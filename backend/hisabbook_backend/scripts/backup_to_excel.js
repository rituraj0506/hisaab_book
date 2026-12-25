/**
 * npm run backup-to-excel -- <backup file> [--out <folder>]
 *
 * Turns a backup file into readable Excel for the client (owner, 25 Dec 2026), one file per
 * account (a test account never mixes into the client's file): Summary,
 * Borrowers, Loans, Payments and EMI schedule, in ₹, with the app's own numbers.
 * - Never touches the live database: the backup is restored into a temporary database in this
 *   laptop's memory, read, and thrown away.
 * - Amounts left / late are as of the backup's day (India time), printed in the file.
 * - Output: <folder>/akfinance_records_<backup stamp>_<account mobile>.xlsx; accounts with no
 *   borrowers or loans get no file. Default folder "AKFinance_excel"
 *   next to the project (outside git). The file holds client data: hand it over, never by
 *   WhatsApp / email. See BACKUP.md.
 */
const fs = require('fs');
const path = require('path');
const mongoose = require('mongoose');
const { MongoMemoryServer } = require('mongodb-memory-server');
const { restore, verifyBackup, FILE_RE } = require('./backup_lib');
const { buildWorkbook, accountsWithData } = require('./backup_excel_lib');
const { buildXlsx } = require('./xlsx_lib');
const { indiaDate } = require('../src/modules/loans/loan.validation');

const DEFAULT_OUT = path.resolve(__dirname, '../../../../AKFinance_excel');

function args(argv) {
  const out = {};
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--out') out.out = argv[(i += 1)];
    else out.file = argv[i];
  }
  return out;
}

const indiaTime = (d) => new Intl.DateTimeFormat('en-GB', {
  timeZone: 'Asia/Kolkata', day: '2-digit', month: '2-digit', year: 'numeric', hour: '2-digit', minute: '2-digit', hourCycle: 'h23',
}).format(d).replace(/\//g, '-').replace(',', '');

/** Writes one Excel per account of `file` into `outDir`; returns each file with its row counts. */
async function backupToExcel(file, outDir) {
  const { header, counts } = await verifyBackup(file);
  const made = new Date(header.createdAt);
  const asOf = indiaDate(made);
  const stamp = path.basename(file).match(FILE_RE);
  const base = `akfinance_records_${stamp ? `${stamp[1]}_${stamp[2]}` : asOf}`;

  const mem = await MongoMemoryServer.create();
  try {
    await mongoose.connect(mem.getUri(), { dbName: 'akfinance_excel' });
    await restore(mongoose.connection.db, file);
    fs.mkdirSync(outDir, { recursive: true });
    const files = [];
    for (const u of await accountsWithData()) {
      const sheets = await buildWorkbook({ ownerId: u._id, asOf, madeAt: indiaTime(made), backupName: path.basename(file) });
      const outFile = path.join(outDir, `${base}_${u.mobile}.xlsx`);
      fs.writeFileSync(outFile, buildXlsx(sheets));
      files.push({ outFile, account: `${u.businessName || u.name} · ${u.mobile}`, rows: Object.fromEntries(sheets.map((s) => [s.name, s.rows.length])) });
    }
    return { files, asOf, counts };
  } finally {
    await mongoose.disconnect();
    await mem.stop();
  }
}

async function main() {
  const a = args(process.argv.slice(2));
  if (!a.file) throw new Error('Usage: npm run backup-to-excel -- <backup file> [--out <folder>]');
  const { files, asOf } = await backupToExcel(path.resolve(a.file), path.resolve(a.out || DEFAULT_OUT));
  if (!files.length) throw new Error('The backup has no borrowers or loans: nothing to write');
  console.log(`As of ${asOf}, one file per account:`);
  for (const f of files) {
    console.log(`OK ${f.outFile}`);
    console.log(`  ${f.account} · ${Object.entries(f.rows).map(([s, n]) => `${s} ${n}`).join(' · ')}`);
  }
}

if (require.main === module) {
  main().catch((err) => {
    console.error(`EXCEL FAILED: ${err.message}`);
    process.exit(1);
  });
}

module.exports = { backupToExcel };
