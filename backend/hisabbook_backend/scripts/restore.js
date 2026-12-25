/**
 * npm run restore -- <backup file> --to <mongodb uri> [--force] [--production]
 *
 * Restores a backup into the database at --to (never a default: you always name the target).
 * - The file is fully checked first; a damaged or cut-off file is refused.
 * - A database that already has documents is refused unless --force (then the backed-up
 *   collections are emptied first).
 * - The live database (MONGODB_URI in .env) is refused unless --production as well.
 * - Indexes are built from the app's models afterwards.
 * Users log in again afterwards (login sessions are not in backups). See docs/BACKUP.md.
 */
require('dotenv').config({ quiet: true });
const mongoose = require('mongoose');
const { restore, verifyBackup } = require('./backup_lib');

function args(argv) {
  const out = { flags: new Set() };
  for (let i = 0; i < argv.length; i += 1) {
    if (argv[i] === '--to') out.to = argv[(i += 1)];
    else if (argv[i].startsWith('--')) out.flags.add(argv[i]);
    else out.file = argv[i];
  }
  return out;
}

async function main() {
  const a = args(process.argv.slice(2));
  if (!a.file || !a.to) {
    throw new Error('Usage: npm run restore -- <backup file> --to <mongodb uri> [--force] [--production]');
  }
  if (a.to === process.env.MONGODB_URI && !a.flags.has('--production')) {
    throw new Error('That is the live database (MONGODB_URI). Add --production only if you really mean it.');
  }
  const { header, counts } = await verifyBackup(a.file);
  console.log(`Backup of "${header.db}" made ${header.createdAt}: ${Object.entries(counts).map(([c, n]) => `${c} ${n}`).join(' · ')}`);

  await mongoose.connect(a.to, { serverSelectionTimeoutMS: 20000 });
  try {
    await restore(mongoose.connection.db, a.file, { force: a.flags.has('--force') });
    // Load every model, then build its indexes (unique loan numbers, receipts …).
    for (const m of ['users/user', 'borrowers/borrower', 'loans/loan', 'loans/loan_counter', 'transactions/transaction', 'payments/receipt_counter', 'collection_requests/collection_request']) {
      require(`../src/modules/${m}.model`);
    }
    for (const model of Object.values(mongoose.models)) await model.syncIndexes();
    console.log(`Restored into "${mongoose.connection.db.databaseName}". Indexes built. Everyone logs in again.`);
  } finally {
    await mongoose.disconnect();
  }
}

main().catch((err) => {
  console.error(`RESTORE FAILED: ${err.message}`);
  process.exit(1);
});
