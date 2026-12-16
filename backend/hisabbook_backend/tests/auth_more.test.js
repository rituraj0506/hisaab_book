/**
 * Module 1 (login / account) — deeper checks on top of auth.test.js:
 * mobile clean-up, password rules, disabled accounts, profile update, session limits,
 * racing requests, the login rate limit, and that no secret ever leaves the server.
 */
const jwt = require('jsonwebtoken');
const { startDb, stopDb, clearDb, api, nextMobile, registerOwner } = require('./helpers');
const User = require('../src/modules/users/user.model');
const env = require('../src/config/env');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const register = (body) => api().post('/api/v1/auth/register').send(body);
const login = (mobile, password) => api().post('/api/v1/auth/login').send({ mobile, password });
const refresh = (refreshToken) => api().post('/api/v1/auth/refresh').send({ refreshToken });
const me = (token) => api().get('/api/v1/auth/me').set('Authorization', `Bearer ${token}`);
const SECRET_LOOK = /passwordHash|refreshSessions|tokenHash|\$2[aby]\$/;

describe('register: input rules', () => {
  test.each([
    ['+91 98765 43210', '9876543210'],
    ['098765-43210', '9876543210'],
    ['91 9876543210', '9876543210'],
    [' 9876543210 ', '9876543210'],
  ])('mobile "%s" is saved as %s and can log in in any of these forms', async (typed, saved) => {
    const res = await register({ name: 'Ramesh', mobile: typed, password: 'Secret@123' });
    expect(res.status).toBe(201);
    expect(res.body.data.user.mobile).toBe(saved);
    expect((await login(saved, 'Secret@123')).status).toBe(200);
    expect((await login(`+91${saved}`, 'Secret@123')).status).toBe(200);
  });

  test('same number typed differently is still a duplicate (409)', async () => {
    expect((await register({ name: 'Amit', mobile: '9876543210', password: 'Secret@123' })).status).toBe(201);
    const again = await register({ name: 'Babu', mobile: '+91 98765 43210', password: 'Secret@123' });
    expect(again.status).toBe(409);
    expect(again.body.message).toBe('This mobile number is already registered');
  });

  test('two sign-ups with one number at the same moment: one wins, the other gets 409', async () => {
    const mobile = nextMobile();
    const results = await Promise.all([
      register({ name: 'Amit', mobile, password: 'Secret@123' }),
      register({ name: 'Babu', mobile, password: 'Secret@123' }),
    ]);
    expect(results.map((r) => r.status).sort()).toEqual([201, 409]);
    expect(await User.countDocuments({ mobile })).toBe(1);
  });

  test.each([
    ['name of 1 letter', { name: 'R' }],
    ['name of only spaces', { name: '    ' }],
    ['name too long', { name: 'x'.repeat(101) }],
    ['password of 7', { password: '1234567' }],
    ['password of 73', { password: 'p'.repeat(73) }],
    ['mobile of 11 digits', { mobile: '98765432101' }],
    ['mobile with letters', { mobile: '98765abcde' }],
    ['business name too long', { businessName: 'b'.repeat(121) }],
    ['name not a string', { name: 12345 }],
  ])('%s → 400', async (_l, change) => {
    const res = await register({ name: 'Ramesh', mobile: nextMobile(), password: 'Secret@123', ...change });
    expect(res.status).toBe(400);
    expect(res.body.success).toBe(false);
  });

  test('passwords of exactly 8 and 72 characters are fine; spaces in a password are kept', async () => {
    expect((await register({ name: 'Amit', mobile: nextMobile(), password: '12345678' })).status).toBe(201);
    expect((await register({ name: 'Babu', mobile: nextMobile(), password: 'p'.repeat(72) })).status).toBe(201);
    const mobile = nextMobile();
    await register({ name: 'Chetan', mobile, password: ' Secret 123 ' });
    expect((await login(mobile, ' Secret 123 ')).status).toBe(200);
    expect((await login(mobile, 'Secret 123')).status).toBe(401);
  });

  test('extra fields like role or status are ignored (no self-promotion)', async () => {
    const res = await register({
      name: 'Ramesh', mobile: nextMobile(), password: 'Secret@123', role: 'admin', status: 'disabled',
    });
    expect(res.status).toBe(201);
    expect(res.body.data.user.role).toBe('owner');
    const saved = await User.findById(res.body.data.user.id).lean();
    expect(saved.status).toBe('active');
  });

  test('name and business name are trimmed', async () => {
    const res = await register({ name: '  Ramesh  ', mobile: nextMobile(), password: 'Secret@123', businessName: '  RT  ' });
    expect(res.body.data.user).toMatchObject({ name: 'Ramesh', businessName: 'RT' });
  });
});

describe('login', () => {
  test.each([
    ['no password', { mobile: '9876543210' }],
    ['empty password', { mobile: '9876543210', password: '' }],
    ['no mobile', { password: 'Secret@123' }],
    ['bad mobile', { mobile: '123', password: 'Secret@123' }],
  ])('%s → 400', async (_l, body) => {
    expect((await api().post('/api/v1/auth/login').send(body)).status).toBe(400);
  });

  test('password is case-sensitive', async () => {
    const o = await registerOwner({ password: 'Secret@123' });
    expect((await login(o.user.mobile, 'secret@123')).status).toBe(401);
  });

  test('a disabled account: login 403, old access token 401, refresh 401', async () => {
    const o = await registerOwner();
    await User.updateOne({ _id: o.user.id }, { status: 'disabled' });
    const res = await login(o.user.mobile, o.password);
    expect(res.status).toBe(403);
    expect(res.body.message).toBe('This account is disabled');
    const old = await me(o.accessToken);
    expect(old.status).toBe(401);
    expect(old.body.message).toBe('Account not active');
    expect((await refresh(o.refreshToken)).status).toBe(401);
  });

  test('a disabled account with a wrong password says only "wrong" (does not reveal the account)', async () => {
    const o = await registerOwner();
    await User.updateOne({ _id: o.user.id }, { status: 'disabled' });
    const res = await login(o.user.mobile, 'Wrong@123');
    expect(res.status).toBe(401);
    expect(res.body.message).toBe('Mobile number or password is wrong');
  });

  test('a deleted account: access and refresh tokens stop working', async () => {
    const o = await registerOwner();
    await User.deleteOne({ _id: o.user.id });
    expect((await me(o.accessToken)).status).toBe(401);
    expect((await refresh(o.refreshToken)).status).toBe(401);
  });
});

describe('tokens', () => {
  test('a token with alg "none" is refused', async () => {
    const o = await registerOwner();
    const head = Buffer.from(JSON.stringify({ alg: 'none', typ: 'JWT' })).toString('base64url');
    const body = Buffer.from(JSON.stringify({ sub: o.user.id, type: 'access', role: 'owner' })).toString('base64url');
    expect((await me(`${head}.${body}.`)).status).toBe(401);
  });

  test('a token for someone else, signed with the wrong secret, is refused', async () => {
    const a = await registerOwner();
    const forged = jwt.sign({ sub: a.user.id, type: 'access' }, 'x'.repeat(40));
    expect((await me(forged)).status).toBe(401);
  });

  test('"Bearer" is required; "Token x" or a bare token is 401', async () => {
    const o = await registerOwner();
    for (const header of [`Token ${o.accessToken}`, o.accessToken, 'Bearer ', 'Bearer']) {
      const res = await api().get('/api/v1/auth/me').set('Authorization', header);
      expect(res.status).toBe(401);
    }
  });

  test('an access token cannot be used to refresh', async () => {
    const o = await registerOwner();
    expect((await refresh(o.accessToken)).status).toBe(401);
    expect((await refresh('garbage')).status).toBe(401);
    expect((await api().post('/api/v1/auth/refresh').send({})).status).toBe(400);
  });

  test('a refresh token sent twice at the same moment works for both (2-minute window, 16 Dec 2026)', async () => {
    const o = await registerOwner();
    const [a, b] = await Promise.all([refresh(o.refreshToken), refresh(o.refreshToken)]);
    expect([a.status, b.status]).toEqual([200, 200]);
  });

  test('at most 10 phones stay logged in: the 11th login drops the oldest', async () => {
    const o = await registerOwner(); // phone 1
    for (let i = 0; i < 10; i += 1) {
      const res = await login(o.user.mobile, o.password);
      expect(res.status).toBe(200);
      await new Promise((r) => setTimeout(r, 2)); // distinct createdAt
    }
    expect((await refresh(o.refreshToken)).status).toBe(401); // the oldest is gone
    const sessions = await User.findById(o.user.id).select('+refreshSessions').lean();
    expect(sessions.refreshSessions.length).toBeLessThanOrEqual(10);
  }, 180000);

  test('logout with a garbage or missing token: harmless 200 / 400', async () => {
    expect((await api().post('/api/v1/auth/logout').send({ refreshToken: 'garbage' })).status).toBe(200);
    expect((await api().post('/api/v1/auth/logout').send({})).status).toBe(400);
  });

  test('after logout the access token still works until it expires (15 min), refresh does not', async () => {
    const o = await registerOwner();
    await api().post('/api/v1/auth/logout').send({ refreshToken: o.refreshToken });
    expect((await me(o.accessToken)).status).toBe(200);
    expect((await refresh(o.refreshToken)).status).toBe(401);
  });
});

describe('profile: GET / PATCH /users/me', () => {
  const getMe = (o) => api().get('/api/v1/users/me').set('Authorization', o.auth);
  const patchMe = (o, body) => api().patch('/api/v1/users/me').set('Authorization', o.auth).send(body);

  test('needs login', async () => {
    expect((await api().get('/api/v1/users/me')).status).toBe(401);
    expect((await api().patch('/api/v1/users/me').send({ name: 'X' })).status).toBe(401);
  });

  test('shows only my own public details', async () => {
    const a = await registerOwner({ name: 'Ramesh' });
    await registerOwner({ name: 'Suresh' });
    const res = await getMe(a);
    expect(res.status).toBe(200);
    expect(JSON.stringify(res.body)).not.toMatch(SECRET_LOOK);
    expect(JSON.stringify(res.body)).toContain('Ramesh');
    expect(JSON.stringify(res.body)).not.toContain('Suresh');
  });

  test('changes name and business name; trims them', async () => {
    const o = await registerOwner();
    const res = await patchMe(o, { name: '  Ramesh Kumar ', businessName: ' RK Finance ' });
    expect(res.status).toBe(200);
    const after = await me(o.accessToken);
    expect(after.body.data.user).toMatchObject({ name: 'Ramesh Kumar', businessName: 'RK Finance' });
  });

  test('cannot change mobile, role, status or password this way', async () => {
    const o = await registerOwner();
    const res = await patchMe(o, { name: 'Ramesh', mobile: '9999999999', role: 'admin', status: 'disabled', password: 'Hacked@123' });
    expect(res.status).toBe(200);
    const saved = await User.findById(o.user.id).lean();
    expect(saved).toMatchObject({ mobile: o.user.mobile, role: 'owner', status: 'active' });
    expect((await login(o.user.mobile, o.password)).status).toBe(200);
    expect((await login(o.user.mobile, 'Hacked@123')).status).toBe(401);
  });

  test.each([
    ['nothing', {}],
    ['only unknown fields', { mobile: '9999999999' }],
    ['name of 1 letter', { name: 'R' }],
    ['business name too long', { businessName: 'b'.repeat(121) }],
  ])('%s → 400', async (_l, body) => {
    const o = await registerOwner();
    expect((await patchMe(o, body)).status).toBe(400);
  });
});

describe('no secrets leave the server', () => {
  test('register, login, refresh and me never include the hash or the sessions', async () => {
    const o = await registerOwner();
    const responses = [
      await login(o.user.mobile, o.password),
      await me(o.accessToken),
      await refresh(o.refreshToken),
      await api().get('/api/v1/users/me').set('Authorization', o.auth),
    ];
    for (const r of responses) {
      expect(r.status).toBe(200);
      expect(JSON.stringify(r.body)).not.toMatch(SECRET_LOOK);
      expect(JSON.stringify(r.body)).not.toContain(o.password);
    }
  });

  test('a 500 never shows the stack trace in the answer', async () => {
    const spy = jest.spyOn(User, 'findById').mockImplementationOnce(() => {
      throw new Error('db exploded');
    });
    const o = await registerOwner();
    const res = await me(o.accessToken);
    spy.mockRestore();
    expect(res.status).toBe(500);
    expect(res.body.message).toBe('Something went wrong. Please try again.');
    expect(JSON.stringify(res.body)).not.toMatch(/db exploded|at .*\.js/);
  });
});

describe('rate limit (off in other tests, switched on here)', () => {
  test('refresh has its own, higher limit: 30 refreshes in a row are fine', async () => {
    const o = await registerOwner();
    const wasTest = env.isTest;
    env.isTest = false;
    try {
      let token = o.refreshToken;
      for (let i = 0; i < 30; i += 1) {
        const res = await refresh(token);
        expect(res.status).toBe(200);
        token = res.body.data.refreshToken;
      }
      // (The next test then still gets its full 20 login tries: separate counters.)
    } finally {
      env.isTest = wasTest;
    }
  }, 180000);

  test('after 20 login tries in 15 minutes the 21st gets 429 with a clear message', async () => {
    const o = await registerOwner();
    const wasTest = env.isTest;
    env.isTest = false;
    try {
      const statuses = [];
      for (let i = 0; i < 21; i += 1) {
        statuses.push((await login(o.user.mobile, 'Wrong@123')).status);
      }
      expect(statuses.slice(0, 20).every((s) => s === 401)).toBe(true);
      expect(statuses[20]).toBe(429);
      const res = await login(o.user.mobile, o.password); // even the right password waits
      expect(res.status).toBe(429);
      expect(res.body.message).toBe('Too many attempts. Please try again in 15 minutes.');
    } finally {
      env.isTest = wasTest;
    }
  });
});
