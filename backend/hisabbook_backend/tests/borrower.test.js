const mongoose = require('mongoose');
const {
  startDb,
  stopDb,
  clearDb,
  api,
  nextMobile,
  registerOwner,
  validAadhaar,
  createBorrower,
} = require('./helpers');
const { verhoeffValid } = require('../src/modules/borrowers/borrower.validation');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const fullBorrower = () => ({
  name: 'Rakesh Kumar',
  mobile: nextMobile(),
  aadhaar: validAadhaar('23456789012'),
  pan: 'abcpe1234f',
  address: { line: 'House 12, Main Road', landmark: 'Near Shiv Mandir', city: 'Rampur', district: 'Rampur', state: 'Uttar Pradesh', pincode: '244901' },
  notes: 'Shop owner',
});

describe('Aadhaar checksum', () => {
  test('accepts a number with the right check digit and rejects a changed digit', () => {
    const good = validAadhaar('23456789012');
    expect(verhoeffValid(good)).toBe(true);
    const bad = `${good.slice(0, 11)}${(Number(good[11]) + 1) % 10}`;
    expect(verhoeffValid(bad)).toBe(false);
  });
});

describe('POST /borrowers', () => {
  test('adds a borrower with all details (201)', async () => {
    const owner = await registerOwner();
    const body = fullBorrower();
    const res = await api().post('/api/v1/borrowers').set('Authorization', owner.auth).send(body);

    expect(res.status).toBe(201);
    const b = res.body.data.borrower;
    expect(b).toMatchObject({
      name: 'Rakesh Kumar',
      mobile: body.mobile,
      aadhaar: body.aadhaar,
      pan: 'ABCPE1234F', // uppercased
      address: body.address,
      notes: 'Shop owner',
      loans: { activeCount: 0, totalOutstanding: 0 },
    });
    expect(b.id).toEqual(expect.any(String));
  });

  test('only name + mobile are required', async () => {
    const owner = await registerOwner();
    const res = await api()
      .post('/api/v1/borrowers')
      .set('Authorization', owner.auth)
      .send({ name: 'Sunita Devi', mobile: nextMobile() });
    expect(res.status).toBe(201);
    expect(res.body.data.borrower).toMatchObject({ aadhaar: null, pan: null, address: null });
  });

  test('cleans Aadhaar typed with spaces', async () => {
    const owner = await registerOwner();
    const a = validAadhaar('34567890123');
    const spaced = `${a.slice(0, 4)} ${a.slice(4, 8)} ${a.slice(8)}`;
    const res = await api()
      .post('/api/v1/borrowers')
      .set('Authorization', owner.auth)
      .send({ name: 'Amit', mobile: nextMobile(), aadhaar: spaced });
    expect(res.status).toBe(201);
    expect(res.body.data.borrower.aadhaar).toBe(a);
  });

  test.each([
    ['missing name', { mobile: '9876543210' }],
    ['missing mobile', { name: 'Rakesh' }],
    ['invalid mobile', { name: 'Rakesh', mobile: '98765' }],
    ['Aadhaar with 11 digits', { name: 'Rakesh', mobile: '9876543210', aadhaar: '23456789012' }],
    ['Aadhaar starting with 1', { name: 'Rakesh', mobile: '9876543210', aadhaar: '123456789012' }],
    ['Aadhaar with wrong check digit', { name: 'Rakesh', mobile: '9876543210', aadhaar: 'WRONG_CHECK' }],
    ['invalid PAN', { name: 'Rakesh', mobile: '9876543210', pan: 'ABC123' }],
    ['PAN with invalid holder type', { name: 'Rakesh', mobile: '9876543210', pan: 'ABCXE1234F' }],
    ['invalid pincode', { name: 'Rakesh', mobile: '9876543210', address: { pincode: '0123' } }],
    ['landmark too long', { name: 'Rakesh', mobile: '9876543210', address: { landmark: 'x'.repeat(121) } }],
  ])('%s returns 400', async (_label, body) => {
    const owner = await registerOwner();
    if (body.aadhaar === 'WRONG_CHECK') {
      const good = validAadhaar('23456789012');
      body.aadhaar = `${good.slice(0, 11)}${(Number(good[11]) + 1) % 10}`;
    }
    const res = await api().post('/api/v1/borrowers').set('Authorization', owner.auth).send(body);
    expect(res.status).toBe(400);
    expect(res.body.errors.length).toBeGreaterThan(0);
  });

  test('same Aadhaar twice for one owner returns 409', async () => {
    const owner = await registerOwner();
    const aadhaar = validAadhaar('45678901234');
    await createBorrower(owner, { aadhaar });
    const res = await api()
      .post('/api/v1/borrowers')
      .set('Authorization', owner.auth)
      .send({ name: 'Someone Else', mobile: nextMobile(), aadhaar });
    expect(res.status).toBe(409);
  });

  test('same PAN twice for one owner returns 409', async () => {
    const owner = await registerOwner();
    await createBorrower(owner, { pan: 'ABCPE1234F' });
    const res = await api()
      .post('/api/v1/borrowers')
      .set('Authorization', owner.auth)
      .send({ name: 'Someone Else', mobile: nextMobile(), pan: 'ABCPE1234F' });
    expect(res.status).toBe(409);
  });

  test('two different owners may each have the same borrower Aadhaar', async () => {
    const a = await registerOwner();
    const b = await registerOwner();
    const aadhaar = validAadhaar('56789012345');
    await createBorrower(a, { aadhaar });
    const res = await api()
      .post('/api/v1/borrowers')
      .set('Authorization', b.auth)
      .send({ name: 'Rakesh', mobile: nextMobile(), aadhaar });
    expect(res.status).toBe(201);
  });

  test('a forged ownerId in the body is ignored', async () => {
    const a = await registerOwner();
    const b = await registerOwner();
    const res = await api()
      .post('/api/v1/borrowers')
      .set('Authorization', a.auth)
      .send({ name: 'Rakesh', mobile: nextMobile(), ownerId: b.user.id });
    expect(res.status).toBe(201);

    const id = res.body.data.borrower.id;
    expect((await api().get(`/api/v1/borrowers/${id}`).set('Authorization', a.auth)).status).toBe(200);
    expect((await api().get(`/api/v1/borrowers/${id}`).set('Authorization', b.auth)).status).toBe(404);
  });

  test('without a token returns 401', async () => {
    const res = await api().post('/api/v1/borrowers').send({ name: 'Rakesh', mobile: nextMobile() });
    expect(res.status).toBe(401);
  });
});

describe('GET /borrowers', () => {
  test('lists newest first with working pagination (no duplicates, none missing)', async () => {
    const owner = await registerOwner();
    const names = ['B1', 'B2', 'B3', 'B4', 'B5'];
    for (const name of names) await createBorrower(owner, { name });

    const seen = [];
    let cursor = null;
    let pages = 0;
    do {
      const url = `/api/v1/borrowers?limit=2${cursor ? `&cursor=${cursor}` : ''}`;
      const res = await api().get(url).set('Authorization', owner.auth);
      expect(res.status).toBe(200);
      seen.push(...res.body.data.items.map((b) => b.name));
      cursor = res.body.data.nextCursor;
      pages += 1;
    } while (cursor && pages < 10);

    expect(pages).toBe(3);
    expect(seen).toEqual(['B5', 'B4', 'B3', 'B2', 'B1']);
  });

  test('search matches name, mobile and city', async () => {
    const owner = await registerOwner();
    await createBorrower(owner, { name: 'Vikram Singh', address: { city: 'Sitapur' } });
    await createBorrower(owner, { name: 'Pawan Saini', mobile: '9123456780' });
    await createBorrower(owner, { name: 'Mohan Yadav' });

    const byName = await api().get('/api/v1/borrowers?search=vikram').set('Authorization', owner.auth);
    expect(byName.body.data.items.map((b) => b.name)).toEqual(['Vikram Singh']);

    const byMobile = await api().get('/api/v1/borrowers?search=912345').set('Authorization', owner.auth);
    expect(byMobile.body.data.items.map((b) => b.name)).toEqual(['Pawan Saini']);

    const byCity = await api().get('/api/v1/borrowers?search=sitapur').set('Authorization', owner.auth);
    expect(byCity.body.data.items.map((b) => b.name)).toEqual(['Vikram Singh']);
  });

  test('search text with regex symbols does not break the query', async () => {
    const owner = await registerOwner();
    await createBorrower(owner, { name: 'Rakesh' });
    const res = await api().get('/api/v1/borrowers?search=(.*').set('Authorization', owner.auth);
    expect(res.status).toBe(200);
    expect(res.body.data.items).toEqual([]);
  });

  test("owner A never sees owner B's borrowers", async () => {
    const a = await registerOwner();
    const b = await registerOwner();
    await createBorrower(a, { name: 'A borrower' });
    await createBorrower(b, { name: 'B borrower' });

    const res = await api().get('/api/v1/borrowers').set('Authorization', a.auth);
    expect(res.body.data.items.map((x) => x.name)).toEqual(['A borrower']);
  });

  test('limit above 50 returns 400', async () => {
    const owner = await registerOwner();
    const res = await api().get('/api/v1/borrowers?limit=500').set('Authorization', owner.auth);
    expect(res.status).toBe(400);
  });
});

describe('GET /borrowers/:id', () => {
  test('returns the borrower', async () => {
    const owner = await registerOwner();
    const created = await createBorrower(owner, fullBorrower());
    const res = await api().get(`/api/v1/borrowers/${created.id}`).set('Authorization', owner.auth);
    expect(res.status).toBe(200);
    expect(res.body.data.borrower).toMatchObject({ id: created.id, name: 'Rakesh Kumar' });
  });

  test("owner B gets 404 for owner A's borrower", async () => {
    const a = await registerOwner();
    const b = await registerOwner();
    const created = await createBorrower(a);
    const res = await api().get(`/api/v1/borrowers/${created.id}`).set('Authorization', b.auth);
    expect(res.status).toBe(404);
  });

  test('unknown id returns 404, malformed id returns 400', async () => {
    const owner = await registerOwner();
    const unknown = new mongoose.Types.ObjectId().toString();
    expect((await api().get(`/api/v1/borrowers/${unknown}`).set('Authorization', owner.auth)).status).toBe(404);
    expect((await api().get('/api/v1/borrowers/not-an-id').set('Authorization', owner.auth)).status).toBe(400);
  });
});

describe('PATCH /borrowers/:id', () => {
  test('updates fields and null removes an optional field', async () => {
    const owner = await registerOwner();
    const created = await createBorrower(owner, fullBorrower());

    const res = await api()
      .patch(`/api/v1/borrowers/${created.id}`)
      .set('Authorization', owner.auth)
      .send({ name: 'Rakesh K.', aadhaar: null });

    expect(res.status).toBe(200);
    expect(res.body.data.borrower.name).toBe('Rakesh K.');
    expect(res.body.data.borrower.aadhaar).toBeNull();
    expect(res.body.data.borrower.pan).toBe('ABCPE1234F');
  });

  test('empty update returns 400', async () => {
    const owner = await registerOwner();
    const created = await createBorrower(owner);
    const res = await api().patch(`/api/v1/borrowers/${created.id}`).set('Authorization', owner.auth).send({});
    expect(res.status).toBe(400);
  });

  test("owner B cannot edit owner A's borrower", async () => {
    const a = await registerOwner();
    const b = await registerOwner();
    const created = await createBorrower(a, { name: 'Original' });

    const res = await api()
      .patch(`/api/v1/borrowers/${created.id}`)
      .set('Authorization', b.auth)
      .send({ name: 'Hacked' });
    expect(res.status).toBe(404);

    const check = await api().get(`/api/v1/borrowers/${created.id}`).set('Authorization', a.auth);
    expect(check.body.data.borrower.name).toBe('Original');
  });

  test('changing to an Aadhaar another borrower has returns 409', async () => {
    const owner = await registerOwner();
    const aadhaar = validAadhaar('67890123456');
    await createBorrower(owner, { aadhaar });
    const second = await createBorrower(owner);
    const res = await api()
      .patch(`/api/v1/borrowers/${second.id}`)
      .set('Authorization', owner.auth)
      .send({ aadhaar });
    expect(res.status).toBe(409);
  });
});
