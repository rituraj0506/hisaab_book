const mongoose = require('mongoose');
const request = require('supertest');
const { MongoMemoryReplSet } = require('mongodb-memory-server');
const app = require('../src/app');
const { verhoeffCheckDigit } = require('../src/modules/borrowers/borrower.validation');

let mongod;

/**
 * Starts a throwaway in-memory MongoDB and builds the indexes (unique checks need them).
 * A one-node replica set, like Atlas, so payments can use database transactions.
 */
async function startDb() {
  mongod = await MongoMemoryReplSet.create({ replSet: { count: 1, storageEngine: 'wiredTiger' } });
  // The MongoDB driver (7.9) loads Node's "os" module with a dynamic import(), which fails
  // inside jest's sandbox and leaves the connection handshake empty. Hand it "os" directly.
  // Only needed under jest; the real server (plain Node) doesn't need this.
  await mongoose.connect(mongod.getUri(), { runtimeAdapters: { os: require('os') } });
  await mongoose.connection.syncIndexes();
}

async function stopDb() {
  await mongoose.disconnect();
  if (mongod) await mongod.stop();
}

async function clearDb() {
  const collections = await mongoose.connection.db.collections();
  await Promise.all(collections.map((c) => c.deleteMany({})));
}

const api = () => request(app);

let mobileCounter = 0;
/** A fresh valid Indian mobile number for each call. */
function nextMobile() {
  mobileCounter += 1;
  return `98${String(10000000 + mobileCounter).slice(-8)}`;
}

/** Registers an owner and returns { user, accessToken, refreshToken, auth }. */
async function registerOwner(overrides = {}) {
  const body = {
    name: 'Ramesh Traders',
    mobile: nextMobile(),
    password: 'Secret@123',
    ...overrides,
  };
  const res = await api().post('/api/v1/auth/register').send(body);
  if (res.status !== 201) throw new Error(`register failed: ${res.status} ${JSON.stringify(res.body)}`);
  const { user, accessToken, refreshToken } = res.body.data;
  return { user, accessToken, refreshToken, password: body.password, auth: `Bearer ${accessToken}` };
}

/** A valid 12-digit Aadhaar (correct Verhoeff check digit) from an 11-digit start. */
function validAadhaar(first11 = '23456789012') {
  return `${first11}${verhoeffCheckDigit(first11)}`;
}

async function createBorrower(owner, overrides = {}) {
  const res = await api()
    .post('/api/v1/borrowers')
    .set('Authorization', owner.auth)
    .send({ name: 'Rakesh Kumar', mobile: nextMobile(), ...overrides });
  if (res.status !== 201) throw new Error(`borrower failed: ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.borrower;
}

module.exports = {
  startDb,
  stopDb,
  clearDb,
  api,
  nextMobile,
  registerOwner,
  validAadhaar,
  createBorrower,
};
