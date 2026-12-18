/**
 * Database backup and restore for AK Finance (owner, 17 Dec 2026).
 *
 * One backup = one small file: `akfinance_<YYYY-MM-DD_HHmm>.backup.json.gz`
 *   line 1      {"format":"akfinance-backup","version":1,"createdAt":…,"db":…}
 *   then        {"c":"<collection>","d":<document as Extended JSON>}  (one per document)
 *   last line   {"end":true,"counts":{"<collection>":n,…}}
 * gzip-compressed. Extended JSON keeps ObjectId and Date types exactly. The last line lets a
 * restore prove the file is complete: a cut-off or damaged file is refused before anything is
 * written.
 *
 * - Read-only on the source: documents are streamed (never all in memory), nothing is written.
 * - Users' login sessions (refreshSessions) are left out: they are useless after a restore and
 *   they are secrets. After a restore everyone logs in again.
 * - Old files are pruned: the newest 14 and the newest of each of the last 12 months are kept.
 */
const fs = require('fs');
const path = require('path');
const readline = require('readline');
const zlib = require('zlib');
const { pipeline } = require('stream/promises');
const { Readable } = require('stream');
const { EJSON } = require('mongoose').mongo.BSON;

const FORMAT = 'akfinance-backup';
const VERSION = 1;
const FILE_RE = /^akfinance_(\d{4}-\d{2}-\d{2})_(\d{4})\.backup\.json\.gz$/;
const KEEP_NEWEST = 14;
const KEEP_MONTHS = 12;
const BATCH = 500;

/** Fields never written to a backup, per collection. */
const LEAVE_OUT = { users: ['refreshSessions'] };

/** "2026-12-17_0105" in India time. */
function stamp(date) {
  const p = Object.fromEntries(
    new Intl.DateTimeFormat('en-GB', {
      timeZone: 'Asia/Kolkata',
      year: 'numeric',
      month: '2-digit',
      day: '2-digit',
      hour: '2-digit',
      minute: '2-digit',
      hourCycle: 'h23',
    })
      .formatToParts(date)
      .map((x) => [x.type, x.value]),
  );
  return `${p.year}-${p.month}-${p.day}_${p.hour}${p.minute}`;
}

const fileNameFor = (date) => `akfinance_${stamp(date)}.backup.json.gz`;

/** Collections of the database (no system ones), A–Z. */
async function collectionNames(db) {
  const list = await db.listCollections({ type: 'collection' }, { nameOnly: true }).toArray();
  return list.map((c) => c.name).filter((n) => !n.startsWith('system.')).sort();
}

/**
 * Writes a backup of `db` (a MongoDB Db) into `dir`. Returns { file, counts, bytes }.
 * Written to a ".part" file first and renamed when complete, so a half-written backup never
 * looks like a good one.
 */
async function backup(db, dir, { now = new Date() } = {}) {
  fs.mkdirSync(dir, { recursive: true });
  const file = path.join(dir, fileNameFor(now));
  const part = `${file}.part`;
  const counts = {};

  async function* lines() {
    yield `${JSON.stringify({ format: FORMAT, version: VERSION, createdAt: now.toISOString(), db: db.databaseName })}\n`;
    for (const name of await collectionNames(db)) {
      counts[name] = 0;
      const drop = LEAVE_OUT[name] ?? [];
      const projection = Object.fromEntries(drop.map((f) => [f, 0]));
      const cursor = db
        .collection(name)
        .find({}, { projection, batchSize: 1000, readPreference: 'secondaryPreferred' })
        .sort({ _id: 1 });
      for await (const doc of cursor) {
        counts[name] += 1;
        yield `${JSON.stringify({ c: name, d: JSON.parse(EJSON.stringify(doc, { relaxed: true })) })}\n`;
      }
    }
    yield `${JSON.stringify({ end: true, counts })}\n`;
  }

  try {
    await pipeline(Readable.from(lines()), zlib.createGzip({ level: 9 }), fs.createWriteStream(part));
    fs.renameSync(part, file);
  } catch (err) {
    fs.rmSync(part, { force: true });
    throw err;
  }
  return { file, counts, bytes: fs.statSync(file).size };
}

/** Each parsed line of a backup file, in order. */
async function* readLines(file) {
  const input = fs.createReadStream(file).pipe(zlib.createGunzip());
  const rl = readline.createInterface({ input, crlfDelay: Infinity });
  for await (const line of rl) {
    if (line.trim()) yield JSON.parse(line);
  }
}

/**
 * Reads the whole file and checks it: right format, every line readable, and the counts in the
 * last line match the documents found. Returns { header, counts }. Throws if anything is wrong.
 */
async function verifyBackup(file) {
  let header = null;
  let trailer = null;
  const found = {};
  try {
    for await (const row of readLines(file)) {
      if (!header) {
        if (row.format !== FORMAT || row.version !== VERSION) throw new Error('not an AK Finance backup');
        header = row;
      } else if (row.end) {
        trailer = row;
      } else if (trailer) {
        throw new Error('data after the end line');
      } else {
        found[row.c] = (found[row.c] ?? 0) + 1;
      }
    }
  } catch (err) {
    throw new Error(`Backup file is damaged or not a backup (${err.message})`);
  }
  if (!header || !trailer) throw new Error('Backup file is incomplete (no end line)');
  for (const name of new Set([...Object.keys(found), ...Object.keys(trailer.counts)])) {
    if ((found[name] ?? 0) !== (trailer.counts[name] ?? 0)) {
      throw new Error(`Backup file is incomplete (${name}: ${found[name] ?? 0} of ${trailer.counts[name]})`);
    }
  }
  return { header, counts: trailer.counts };
}

/**
 * Restores a backup into `db`. Refuses a database that already has documents unless
 * `force` (then the backed-up collections are emptied first). The file is fully checked before
 * anything is written. Returns the counts restored.
 */
async function restore(db, file, { force = false } = {}) {
  const { counts } = await verifyBackup(file);
  const existing = await collectionNames(db);
  if (!force) {
    for (const name of existing) {
      if ((await db.collection(name).estimatedDocumentCount()) > 0) {
        throw new Error(`Database "${db.databaseName}" is not empty (${name}). Restore into an empty database, or use --force.`);
      }
    }
  } else {
    for (const name of Object.keys(counts)) {
      if (existing.includes(name)) await db.collection(name).deleteMany({});
    }
  }

  let batch = [];
  let current = null;
  const flush = async () => {
    if (batch.length) await db.collection(current).insertMany(batch, { ordered: false });
    batch = [];
  };
  let first = true;
  for await (const row of readLines(file)) {
    if (first) {
      first = false;
      continue;
    }
    if (row.end) break;
    if (row.c !== current) {
      await flush();
      current = row.c;
    }
    batch.push(EJSON.deserialize(row.d, { relaxed: false }));
    if (batch.length >= BATCH) await flush();
  }
  await flush();
  return counts;
}

/**
 * Deletes old backups in `dir`: keeps the newest KEEP_NEWEST, and the newest of each of the last
 * KEEP_MONTHS months. Only files named like a backup are touched. Returns the names deleted.
 */
function prune(dir) {
  const files = fs
    .readdirSync(dir)
    .filter((f) => FILE_RE.test(f))
    .sort()
    .reverse(); // newest first (the name sorts by date and time)
  const keep = new Set(files.slice(0, KEEP_NEWEST));
  const months = new Set();
  for (const f of files) {
    const month = f.match(FILE_RE)[1].slice(0, 7);
    if (!months.has(month) && months.size < KEEP_MONTHS) {
      months.add(month);
      keep.add(f);
    }
  }
  const gone = files.filter((f) => !keep.has(f));
  for (const f of gone) fs.rmSync(path.join(dir, f));
  return gone;
}

/** "12.4 KB" */
const size = (bytes) =>
  bytes < 1024 ? `${bytes} B` : bytes < 1048576 ? `${(bytes / 1024).toFixed(1)} KB` : `${(bytes / 1048576).toFixed(1)} MB`;

module.exports = { backup, verifyBackup, restore, prune, fileNameFor, size, FILE_RE, KEEP_NEWEST, KEEP_MONTHS };
