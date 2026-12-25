/**
 * npm run backup  — backs up the database in MONGODB_URI (read-only) into BACKUP_DIR, checks the
 * new file, then prunes old ones. See docs/BACKUP.md.
 *
 *   BACKUP_DIR   where files go. Default: a folder "AKFinance_backups" next to the project
 *                (outside git). Point it at a Google Drive / OneDrive folder for an off-laptop copy.
 *   EXCEL_DIR    where the month's Excel goes (monthly_excel.js). Default: "AKFinance_excel/monthly"
 *                next to the project. On a month's last day the backup also makes its Excel.
 */
require('dotenv').config({ quiet: true });
const path = require('path');
const { MongoClient } = require('mongoose').mongo;
const { backup, verifyBackup, prune, size } = require('./backup_lib');
const { makeMonthlyExcel } = require('./monthly_excel');
const { todayInIndia } = require('../src/modules/loans/loan.validation');

const DEFAULT_DIR = path.resolve(__dirname, '../../../../AKFinance_backups');
const DEFAULT_EXCEL_DIR = path.resolve(__dirname, '../../../../AKFinance_excel/monthly');

async function main() {
  const uri = process.env.MONGODB_URI;
  if (!uri) throw new Error('MONGODB_URI is not set (backend .env)');
  const dir = path.resolve(process.env.BACKUP_DIR || DEFAULT_DIR);
  const started = Date.now();

  const client = new MongoClient(uri, { serverSelectionTimeoutMS: 20000 });
  try {
    await client.connect();
    const { file, counts, bytes } = await backup(client.db(), dir);
    await verifyBackup(file);
    const gone = prune(dir);
    const total = Object.values(counts).reduce((a, b) => a + b, 0);
    console.log(`[${new Date().toISOString()}] OK ${path.basename(file)} · ${total} documents · ${size(bytes)} · ${((Date.now() - started) / 1000).toFixed(1)} s`);
    console.log(`  ${Object.entries(counts).map(([c, n]) => `${c} ${n}`).join(' · ')}`);
    if (gone.length) console.log(`  removed old: ${gone.join(', ')}`);
  } finally {
    await client.close();
  }

  // The month's Excel. A failure here never undoes the backup above: it is logged on its own line.
  try {
    for (const f of await makeMonthlyExcel(dir, path.resolve(process.env.EXCEL_DIR || DEFAULT_EXCEL_DIR), todayInIndia())) {
      console.log(`  monthly Excel: ${f}`);
    }
  } catch (err) {
    console.error(`[${new Date().toISOString()}] MONTHLY EXCEL FAILED: ${err.message}`);
  }
}

main().catch((err) => {
  console.error(`[${new Date().toISOString()}] BACKUP FAILED: ${err.message}`);
  process.exit(1);
});
