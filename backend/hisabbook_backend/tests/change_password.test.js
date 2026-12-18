/**
 * POST /auth/change-password (owner, 18 Dec 2026).
 */
const { startDb, stopDb, clearDb, api, registerOwner } = require('./helpers');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const change = (auth, body) => api().post('/api/v1/auth/change-password').set('Authorization', auth).send(body);
const login = (mobile, password) => api().post('/api/v1/auth/login').send({ mobile, password });
const me = (accessToken) => api().get('/api/v1/auth/me').set('Authorization', `Bearer ${accessToken}`);
const refresh = (refreshToken) => api().post('/api/v1/auth/refresh').send({ refreshToken });

test('the password changes: the new one logs in, the old one no longer does', async () => {
  const owner = await registerOwner();
  const res = await change(owner.auth, { currentPassword: owner.password, newPassword: 'NewSecret@456' });
  expect(res.status).toBe(200);
  expect(res.body.data.accessToken).toEqual(expect.any(String));
  expect(res.body.data.refreshToken).toEqual(expect.any(String));
  expect(JSON.stringify(res.body)).not.toMatch(/passwordHash|\$2[aby]\$/);

  expect((await login(owner.user.mobile, owner.password)).status).toBe(401);
  expect((await login(owner.user.mobile, 'NewSecret@456')).status).toBe(200);
});

test('this phone stays logged in with the new tokens; every other phone is logged out at once', async () => {
  const owner = await registerOwner();
  const phone2 = (await login(owner.user.mobile, owner.password)).body.data;

  const res = await change(owner.auth, { currentPassword: owner.password, newPassword: 'NewSecret@456' });
  const mine = res.body.data;

  expect((await me(mine.accessToken)).status).toBe(200);
  expect((await refresh(mine.refreshToken)).status).toBe(200);

  const other = await me(phone2.accessToken); // not expired, but older than the change
  expect(other.status).toBe(401);
  expect(other.body.message).toBe('Password was changed. Please log in again.');
  expect((await refresh(phone2.refreshToken)).status).toBe(401);
  expect((await me(owner.accessToken)).status).toBe(401); // this phone's old token too
});

test('the other phone trying its old refresh token does not log out the phone that changed it', async () => {
  const owner = await registerOwner();
  const phone2 = (await login(owner.user.mobile, owner.password)).body.data;
  const mine = (await change(owner.auth, { currentPassword: owner.password, newPassword: 'NewSecret@456' })).body.data;

  expect((await refresh(phone2.refreshToken)).status).toBe(401);
  expect((await refresh(phone2.refreshToken)).status).toBe(401); // again, later
  expect((await refresh(owner.refreshToken)).status).toBe(401); // this phone's old one too

  expect((await me(mine.accessToken)).status).toBe(200);
  expect((await refresh(mine.refreshToken)).status).toBe(200); // still logged in
});

test('a wrong current password is 400 (never 401, which would log the app out); nothing changes', async () => {
  const owner = await registerOwner();
  const res = await change(owner.auth, { currentPassword: 'Wrong@1234', newPassword: 'NewSecret@456' });
  expect(res.status).toBe(400);
  expect(res.body.code).toBe('WRONG_PASSWORD');
  expect(res.body.errors).toEqual([{ field: 'currentPassword', message: 'Current password is wrong' }]);

  expect((await login(owner.user.mobile, owner.password)).status).toBe(200);
  expect((await me(owner.accessToken)).status).toBe(200);
  expect((await refresh(owner.refreshToken)).status).toBe(200);
});

test.each([
  ['the same as now', (o) => ({ currentPassword: o.password, newPassword: o.password }), /different/],
  ['too short', (o) => ({ currentPassword: o.password, newPassword: 'short' }), /at least 8/],
  ['no current password', () => ({ newPassword: 'NewSecret@456' }), /Current password is required/],
])('refused: %s', async (_, body, message) => {
  const owner = await registerOwner();
  const res = await change(owner.auth, body(owner));
  expect(res.status).toBe(400);
  expect(JSON.stringify(res.body)).toMatch(message);
  expect((await login(owner.user.mobile, owner.password)).status).toBe(200);
});

test('without login: 401', async () => {
  const res = await api().post('/api/v1/auth/change-password').send({ currentPassword: 'a', newPassword: 'NewSecret@456' });
  expect(res.status).toBe(401);
});

test('older users without passwordChangedAt keep working', async () => {
  const owner = await registerOwner();
  expect((await me(owner.accessToken)).status).toBe(200);
});
