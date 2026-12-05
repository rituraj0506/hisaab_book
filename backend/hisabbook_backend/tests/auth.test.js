const jwt = require('jsonwebtoken');
const { startDb, stopDb, clearDb, api, nextMobile, registerOwner } = require('./helpers');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

describe('POST /auth/register', () => {
  test('creates an account and returns tokens (201)', async () => {
    const mobile = nextMobile();
    const res = await api()
      .post('/api/v1/auth/register')
      .send({ name: 'Ramesh', mobile: `+91 ${mobile}`, password: 'Secret@123', businessName: 'Ramesh Traders' });

    expect(res.status).toBe(201);
    expect(res.body.success).toBe(true);
    expect(res.body.data.user).toMatchObject({ name: 'Ramesh', mobile, businessName: 'Ramesh Traders', role: 'owner' });
    expect(res.body.data.accessToken).toEqual(expect.any(String));
    expect(res.body.data.refreshToken).toEqual(expect.any(String));
  });

  test('never returns the password or its hash', async () => {
    const res = await api()
      .post('/api/v1/auth/register')
      .send({ name: 'Ramesh', mobile: nextMobile(), password: 'Secret@123' });
    const text = JSON.stringify(res.body);
    expect(text).not.toMatch(/passwordHash|Secret@123|\$2b\$/);
  });

  test('duplicate mobile returns 409', async () => {
    const mobile = nextMobile();
    const first = await api().post('/api/v1/auth/register').send({ name: 'Ramesh', mobile, password: 'Secret@123' });
    expect(first.status).toBe(201);
    const res = await api().post('/api/v1/auth/register').send({ name: 'Another', mobile, password: 'Secret@123' });
    expect(res.status).toBe(409);
  });

  test.each([
    ['missing name', { mobile: '9876543210', password: 'Secret@123' }],
    ['short password', { name: 'Ramesh', mobile: '9876543210', password: 'short' }],
    ['invalid mobile', { name: 'Ramesh', mobile: '12345', password: 'Secret@123' }],
    ['mobile starting with 5', { name: 'Ramesh', mobile: '5876543210', password: 'Secret@123' }],
  ])('%s returns 400 with field errors', async (_label, body) => {
    const res = await api().post('/api/v1/auth/register').send(body);
    expect(res.status).toBe(400);
    expect(res.body.success).toBe(false);
    expect(res.body.errors.length).toBeGreaterThan(0);
  });

  test('malformed JSON returns 400', async () => {
    const res = await api()
      .post('/api/v1/auth/register')
      .set('Content-Type', 'application/json')
      .send('{"name": ');
    expect(res.status).toBe(400);
  });
});

describe('POST /auth/login', () => {
  test('correct mobile + password returns tokens', async () => {
    const owner = await registerOwner();
    const res = await api()
      .post('/api/v1/auth/login')
      .send({ mobile: owner.user.mobile, password: owner.password });
    expect(res.status).toBe(200);
    expect(res.body.data.accessToken).toEqual(expect.any(String));
    expect(res.body.data.user.id).toBe(owner.user.id);
  });

  test('wrong password returns 401', async () => {
    const owner = await registerOwner();
    const res = await api()
      .post('/api/v1/auth/login')
      .send({ mobile: owner.user.mobile, password: 'Wrong@123' });
    expect(res.status).toBe(401);
  });

  test('unknown mobile returns the same 401 message as a wrong password', async () => {
    const owner = await registerOwner();
    const wrongPassword = await api()
      .post('/api/v1/auth/login')
      .send({ mobile: owner.user.mobile, password: 'Wrong@123' });
    const unknownMobile = await api()
      .post('/api/v1/auth/login')
      .send({ mobile: nextMobile(), password: 'Wrong@123' });
    expect(unknownMobile.status).toBe(401);
    expect(unknownMobile.body.message).toBe(wrongPassword.body.message);
  });
});

describe('GET /auth/me and protected routes', () => {
  test('returns the current user with a valid token', async () => {
    const owner = await registerOwner();
    const res = await api().get('/api/v1/auth/me').set('Authorization', owner.auth);
    expect(res.status).toBe(200);
    expect(res.body.data.user.id).toBe(owner.user.id);
  });

  test('missing token returns 401', async () => {
    const res = await api().get('/api/v1/auth/me');
    expect(res.status).toBe(401);
  });

  test('garbage token returns 401', async () => {
    const res = await api().get('/api/v1/auth/me').set('Authorization', 'Bearer not-a-token');
    expect(res.status).toBe(401);
  });

  test('expired token returns 401 "Session expired"', async () => {
    const owner = await registerOwner();
    const expired = jwt.sign(
      { sub: owner.user.id, role: 'owner', type: 'access', exp: Math.floor(Date.now() / 1000) - 60 },
      process.env.JWT_ACCESS_SECRET,
    );
    const res = await api().get('/api/v1/auth/me').set('Authorization', `Bearer ${expired}`);
    expect(res.status).toBe(401);
    expect(res.body.message).toBe('Session expired');
  });

  test('a refresh token cannot be used as an access token', async () => {
    const owner = await registerOwner();
    const res = await api().get('/api/v1/auth/me').set('Authorization', `Bearer ${owner.refreshToken}`);
    expect(res.status).toBe(401);
  });

  test('token signed with another secret returns 401', async () => {
    const owner = await registerOwner();
    const forged = jwt.sign({ sub: owner.user.id, type: 'access' }, 'some-other-secret-that-is-long-enough!!');
    const res = await api().get('/api/v1/auth/me').set('Authorization', `Bearer ${forged}`);
    expect(res.status).toBe(401);
  });
});

describe('POST /auth/refresh and /auth/logout', () => {
  test('refresh returns a new pair and the old refresh token stops working', async () => {
    const owner = await registerOwner();

    const first = await api().post('/api/v1/auth/refresh').send({ refreshToken: owner.refreshToken });
    expect(first.status).toBe(200);
    expect(first.body.data.refreshToken).not.toBe(owner.refreshToken);

    const reused = await api().post('/api/v1/auth/refresh').send({ refreshToken: owner.refreshToken });
    expect(reused.status).toBe(401);
  });

  test('reusing an old refresh token logs out every device', async () => {
    const owner = await registerOwner();
    const rotated = await api().post('/api/v1/auth/refresh').send({ refreshToken: owner.refreshToken });
    const newRefresh = rotated.body.data.refreshToken;

    // Someone replays the old token...
    await api().post('/api/v1/auth/refresh').send({ refreshToken: owner.refreshToken });

    // ...so the newest token is revoked too.
    const res = await api().post('/api/v1/auth/refresh').send({ refreshToken: newRefresh });
    expect(res.status).toBe(401);
  });

  test('logout revokes the refresh token', async () => {
    const owner = await registerOwner();
    const logout = await api().post('/api/v1/auth/logout').send({ refreshToken: owner.refreshToken });
    expect(logout.status).toBe(200);

    const res = await api().post('/api/v1/auth/refresh').send({ refreshToken: owner.refreshToken });
    expect(res.status).toBe(401);
  });

  test('logout twice is harmless', async () => {
    const owner = await registerOwner();
    await api().post('/api/v1/auth/logout').send({ refreshToken: owner.refreshToken });
    const again = await api().post('/api/v1/auth/logout').send({ refreshToken: owner.refreshToken });
    expect(again.status).toBe(200);
  });

  test('logging out one device keeps the other logged in', async () => {
    const owner = await registerOwner();
    const phone2 = await api()
      .post('/api/v1/auth/login')
      .send({ mobile: owner.user.mobile, password: owner.password });

    await api().post('/api/v1/auth/logout').send({ refreshToken: owner.refreshToken });

    const res = await api().post('/api/v1/auth/refresh').send({ refreshToken: phone2.body.data.refreshToken });
    expect(res.status).toBe(200);
  });
});

describe('health and unknown routes', () => {
  test('GET /health reports the database connected', async () => {
    const res = await api().get('/health');
    expect(res.status).toBe(200);
    expect(res.body.database).toBe('connected');
  });

  test('unknown route returns 404', async () => {
    const res = await api().get('/api/v1/nothing-here');
    expect(res.status).toBe(404);
  });
});
