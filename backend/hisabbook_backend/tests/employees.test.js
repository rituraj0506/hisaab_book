/**
 * Employee panel, Feature 1: the lender adds employees and gives them a login.
 * (Which routes an employee may use: isolation_sweep.test.js.)
 */
const mongoose = require('mongoose');
const { startDb, stopDb, clearDb, api, nextMobile, registerOwner, createEmployee } = require('./helpers');
const User = require('../src/modules/users/user.model');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const V1 = '/api/v1';
const as = (who, method, url, body) => {
  const req = api()[method](`${V1}${url}`).set('Authorization', who.auth ?? `Bearer ${who}`);
  return body ? req.send(body) : req;
};
const login = (mobile, password) => api().post(`${V1}/auth/login`).send({ mobile, password });
const refresh = (refreshToken) => api().post(`${V1}/auth/refresh`).send({ refreshToken });
const add = (owner, body = {}) => as(owner, 'post', '/employees', { name: 'Suresh Kumar', mobile: nextMobile(), ...body });

test('add: all details saved, temporary password given once and stored only as a hash', async () => {
  const owner = await registerOwner();
  const res = await add(owner, {
    name: ' Suresh Kumar ', mobile: '+91 98765 43210', designation: 'Field officer', address: 'Rampur, Bareilly', joinedOn: '2026-12-01',
  });
  expect(res.status).toBe(201);
  const { employee, password } = res.body.data;
  expect(employee).toMatchObject({
    name: 'Suresh Kumar', mobile: '9876543210', designation: 'Field officer', address: 'Rampur, Bareilly',
    joinedOn: '2026-12-01', active: true, mustChangePassword: true, lastLoginAt: null,
  });
  expect(password).toMatch(/^Akf-\d{4}-[a-z]{4}$/);

  const list = await as(owner, 'get', '/employees');
  const one = await as(owner, 'get', `/employees/${employee.id}`);
  for (const r of [list, one]) {
    expect(r.status).toBe(200);
    expect(JSON.stringify(r.body)).not.toMatch(/passwordHash|\$2[aby]\$|Akf-/);
  }
  expect(JSON.stringify(await User.findById(employee.id).select('+passwordHash').lean())).not.toContain(password);
});

test('only name and mobile are needed; bad details are refused with a clear message', async () => {
  const owner = await registerOwner();
  expect((await add(owner)).status).toBe(201);
  for (const [body, text] of [
    [{ name: 'S' }, 'Name is too short'],
    [{ mobile: '12345' }, 'Enter a valid 10-digit mobile number'],
    [{ joinedOn: '2026-02-30' }, 'Joining date: use a real date, YYYY-MM-DD'],
    [{ designation: 'x'.repeat(61) }, 'Designation: at most 60 letters'],
  ]) {
    const res = await add(owner, body);
    expect(res.status).toBe(400);
    expect(res.body.errors[0].message).toBe(text);
  }
});

test('role, ownerId, status in the request are ignored', async () => {
  const owner = await registerOwner();
  const other = await registerOwner();
  const res = await add(owner, { role: 'owner', ownerId: other.user.id, status: 'disabled' });
  const saved = await User.findById(res.body.data.employee.id).lean();
  expect([saved.role, String(saved.ownerId), saved.status]).toEqual(['employee', owner.user.id, 'active']);
});

test('a mobile that already has an account is refused, without naming anyone else', async () => {
  const a = await registerOwner({ name: 'Lender A' });
  const b = await registerOwner({ name: 'Lender B' });
  const { employee } = (await add(b, { name: 'Belongs To B' })).body.data;

  const mineAgain = await add(b, { mobile: employee.mobile });
  expect([mineAgain.status, mineAgain.body.code]).toEqual([409, 'EMPLOYEE_EXISTS']);
  for (const mobile of [employee.mobile, b.user.mobile, a.user.mobile]) {
    const res = await add(a, { mobile });
    expect([res.status, res.body.code]).toEqual([409, 'MOBILE_TAKEN']);
    expect(res.body.message).not.toMatch(/Belongs|Lender/);
  }
});

test('two taps at the same moment make one employee', async () => {
  const owner = await registerOwner();
  const mobile = nextMobile();
  const res = await Promise.all([add(owner, { mobile }), add(owner, { mobile })]);
  expect(res.map((r) => r.status).sort()).toEqual([201, 409]);
  expect(await User.countDocuments({ mobile })).toBe(1);
});

test('first login: only "me" and change password work until the own password is set', async () => {
  const owner = await registerOwner();
  const { employee, password } = (await add(owner, { designation: 'Agent' })).body.data;
  const first = await login(employee.mobile, password);
  expect(first.status).toBe(200);
  expect(first.body.data.user).toMatchObject({ role: 'employee', mustChangePassword: true, designation: 'Agent' });
  const token = first.body.data.accessToken;

  expect((await as(token, 'get', '/auth/me')).status).toBe(200);
  for (const url of ['/users/me', '/borrowers', '/dashboard']) {
    const res = await as(token, 'get', url);
    expect([url, res.status, res.body.code]).toEqual([url, 403, 'MUST_CHANGE_PASSWORD']);
  }
  // Swapping tokens does not get around it.
  const swapped = await refresh(first.body.data.refreshToken);
  expect(swapped.body.data.user.mustChangePassword).toBe(true);

  const changed = await as(swapped.body.data.accessToken, 'post', '/auth/change-password', {
    currentPassword: password, newPassword: 'MyOwn@1234',
  });
  expect(changed.body.data.user.mustChangePassword).toBe(false);
  expect((await as(changed.body.data.accessToken, 'get', '/users/me')).status).toBe(200);
  expect((await login(employee.mobile, password)).status).toBe(401);
  expect((await login(employee.mobile, 'MyOwn@1234')).status).toBe(200);
  expect((await as(owner, 'get', `/employees/${employee.id}`)).body.data.employee.mustChangePassword).toBe(false);
});

test('turning the login off: out at once on every phone, cannot log in; on again: can', async () => {
  const owner = await registerOwner();
  const e = await createEmployee(owner);
  const off = await as(owner, 'post', `/employees/${e.id}/disable`);
  expect(off.body.data.employee.active).toBe(false);

  expect((await as(e, 'get', '/auth/me')).status).toBe(401);
  expect((await refresh(e.refreshToken)).status).toBe(401);
  expect((await login(e.mobile, e.password)).status).toBe(403);

  expect((await as(owner, 'post', `/employees/${e.id}/enable`)).body.data.employee.active).toBe(true);
  expect((await as(e, 'get', '/auth/me')).status).toBe(401); // the old phone session stays ended
  expect((await login(e.mobile, e.password)).status).toBe(200);
});

test("a lender whose account is disabled: their employees are out too", async () => {
  const owner = await registerOwner();
  const e = await createEmployee(owner);
  await User.updateOne({ _id: owner.user.id }, { $set: { status: 'disabled' } });
  expect((await as(e, 'get', '/auth/me')).status).toBe(401);
  expect((await refresh(e.refreshToken)).status).toBe(401);
  expect((await login(e.mobile, e.password)).status).toBe(403);
});

test('reset password: logged out everywhere, a new temporary password to change again', async () => {
  const owner = await registerOwner();
  const e = await createEmployee(owner);
  const res = await as(owner, 'post', `/employees/${e.id}/reset-password`);
  const { password, employee } = res.body.data;
  expect(employee.mustChangePassword).toBe(true);
  expect((await as(e, 'get', '/auth/me')).status).toBe(401);
  expect((await refresh(e.refreshToken)).status).toBe(401);
  expect((await login(e.mobile, e.password)).status).toBe(401);
  expect((await login(e.mobile, password)).body.data.user.mustChangePassword).toBe(true);
});

test('edit: change, clear and keep fields; a new mobile is the new login', async () => {
  const owner = await registerOwner();
  const e = await createEmployee(owner, { designation: 'Agent', address: 'Rampur', joinedOn: '2026-12-01' });
  const mobile = nextMobile();
  const res = await as(owner, 'patch', `/employees/${e.id}`, { name: 'Suresh K', mobile, designation: '', joinedOn: null });
  expect(res.status).toBe(200);
  expect(res.body.data.employee).toMatchObject({ name: 'Suresh K', mobile, designation: null, address: 'Rampur', joinedOn: null });
  expect((await login(e.mobile, e.password)).status).toBe(401);
  expect((await login(mobile, e.password)).status).toBe(200);

  expect((await as(owner, 'patch', `/employees/${e.id}`, { mobile })).status).toBe(200); // same number again
  expect((await as(owner, 'patch', `/employees/${e.id}`, { mobile: owner.user.mobile })).status).toBe(409);
  expect((await as(owner, 'patch', `/employees/${e.id}`, {})).status).toBe(400);
});

test('the list: own employees only, active first, then A to Z; the lender is not in it', async () => {
  const owner = await registerOwner();
  const other = await registerOwner();
  await add(other, { name: 'Not Mine' });
  await add(owner, { name: 'vikas' });
  const amit = (await add(owner, { name: 'Amit' })).body.data.employee;
  await add(owner, { name: 'Bina' });
  await as(owner, 'post', `/employees/${amit.id}/disable`);
  const { items } = (await as(owner, 'get', '/employees')).body.data;
  expect(items.map((e) => e.name)).toEqual(['Bina', 'vikas', 'Amit']);
  // A lender is never an "employee", so cannot be disabled through this route.
  expect((await as(owner, 'post', `/employees/${owner.user.id}/disable`)).status).toBe(404);
});

test('an old account saved without a role still works as a lender', async () => {
  const owner = await registerOwner();
  await mongoose.connection.db.collection('users').updateOne({ mobile: owner.user.mobile }, { $unset: { role: 1 } });
  expect((await as(owner, 'get', '/dashboard')).status).toBe(200);
  expect((await login(owner.user.mobile, owner.password)).status).toBe(200);
});
