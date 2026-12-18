/**
 * Admin password reset script (owner, 18 Dec 2026). In-memory database only.
 */
const fs = require('fs');
const os = require('os');
const path = require('path');
const User = require('../src/modules/users/user.model');
const { resetPassword, findAccount, temporaryPassword, cleanMobile } = require('../scripts/reset_password_lib');
const { startDb, stopDb, clearDb, api, registerOwner } = require('./helpers');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

let logFile;
beforeEach(() => {
  logFile = path.join(fs.mkdtempSync(path.join(os.tmpdir(), 'akf-reset-')), 'reset.log');
});

const login = (mobile, password) => api().post('/api/v1/auth/login').send({ mobile, password });
const reset = (mobile) => resetPassword(User, mobile, { rounds: 4, logFile });

test('the temporary password logs in; the old one no longer does', async () => {
  const owner = await registerOwner();
  const { password, user } = await reset(owner.user.mobile);
  expect(user.mobile).toBe(owner.user.mobile);
  expect(password).toMatch(/^Akf-\d{4}-[a-z]{4}$/);

  expect((await login(owner.user.mobile, owner.password)).status).toBe(401);
  const res = await login(owner.user.mobile, password);
  expect(res.status).toBe(200);

  // Then a new password of their own, through Change password.
  const changed = await api().post('/api/v1/auth/change-password')
    .set('Authorization', `Bearer ${res.body.data.accessToken}`)
    .send({ currentPassword: password, newPassword: 'MyOwn@2027' });
  expect(changed.status).toBe(200);
  expect((await login(owner.user.mobile, password)).status).toBe(401);
});

test('every phone of the account is logged out at once', async () => {
  const owner = await registerOwner();
  const phone2 = (await login(owner.user.mobile, owner.password)).body.data;
  await reset(owner.user.mobile);
  for (const token of [owner.accessToken, phone2.accessToken]) {
    expect((await api().get('/api/v1/auth/me').set('Authorization', `Bearer ${token}`)).status).toBe(401);
  }
  for (const r of [owner.refreshToken, phone2.refreshToken]) {
    expect((await api().post('/api/v1/auth/refresh').send({ refreshToken: r })).status).toBe(401);
  }
});

test('other accounts are not touched', async () => {
  const owner = await registerOwner();
  const other = await registerOwner({ name: 'Other' });
  await reset(owner.user.mobile);
  expect((await login(other.user.mobile, other.password)).status).toBe(200);
  expect((await api().get('/api/v1/auth/me').set('Authorization', other.auth)).status).toBe(200);
});

test('mobile written any usual way; wrong or unknown numbers are refused', async () => {
  const owner = await registerOwner();
  const m = owner.user.mobile;
  expect(cleanMobile(`+91 ${m.slice(0, 5)}-${m.slice(5)}`)).toBe(m);
  expect((await findAccount(User, `0${m}`)).mobile).toBe(m);
  expect(() => cleanMobile('12345')).toThrow(/valid 10-digit/);
  await expect(reset('9000000999')).rejects.toThrow(/No account with mobile 9000000999/);
});

test('reset.log gets one line per reset, never the password', async () => {
  const owner = await registerOwner();
  const { password } = await reset(owner.user.mobile);
  await reset(owner.user.mobile);
  const lines = fs.readFileSync(logFile, 'utf8').trim().split('\n');
  expect(lines).toHaveLength(2);
  expect(lines[0]).toContain(`reset password of ${owner.user.mobile}`);
  expect(fs.readFileSync(logFile, 'utf8')).not.toContain(password);
});

test('temporary passwords are random and pass the password rules', () => {
  const seen = new Set(Array.from({ length: 200 }, temporaryPassword));
  expect(seen.size).toBe(200);
  for (const p of seen) expect(p.length).toBeGreaterThanOrEqual(8);
});
