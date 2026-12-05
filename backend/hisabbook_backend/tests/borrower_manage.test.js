// Edit history, delete, restore and the "deleted person comes back" flow.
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
const Loan = require('../src/modules/loans/loan.model');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const AADHAAR = validAadhaar('23456789012');

async function giveLoan(owner, borrowerId, principal = 50000) {
  const res = await api()
    .post('/api/v1/loans')
    .set('Authorization', owner.auth)
    .send({ borrowerId, principal, ratePercent: 2, startDate: '2026-11-01' });
  if (res.status !== 201) throw new Error(`loan failed: ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
}

/** There is no settle API yet, so tests close loans directly. */
const closeAllLoans = (borrowerId) =>
  Loan.updateMany({ borrowerId }, { $set: { status: 'closed' } });

const get = (owner, id) => api().get(`/api/v1/borrowers/${id}`).set('Authorization', owner.auth);
const patch = (owner, id, body) =>
  api().patch(`/api/v1/borrowers/${id}`).set('Authorization', owner.auth).send(body);
const del = (owner, id) => api().delete(`/api/v1/borrowers/${id}`).set('Authorization', owner.auth);
const restore = (owner, id, body = {}) =>
  api().post(`/api/v1/borrowers/${id}/restore`).set('Authorization', owner.auth).send(body);
const create = (owner, body) =>
  api().post('/api/v1/borrowers').set('Authorization', owner.auth).send(body);
const list = (owner, query = '') =>
  api().get(`/api/v1/borrowers${query}`).set('Authorization', owner.auth);

describe('edit history (PATCH)', () => {
  test('records only fields that changed, newest first', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner, { name: 'Rakesh', address: { city: 'Rampur' } });

    await patch(owner, b.id, { name: 'Rakesh Kumar', mobile: b.mobile });
    const res = await patch(owner, b.id, { address: { city: 'Sitapur', landmark: 'Near Shiv Mandir' } });

    expect(res.status).toBe(200);
    const { history } = res.body.data.borrower;
    expect(history).toHaveLength(2);
    expect(history[0].action).toBe('updated');
    expect(history[0].changes).toEqual([
      { field: 'address.landmark', from: null, to: 'Near Shiv Mandir' },
      { field: 'address.city', from: 'Rampur', to: 'Sitapur' },
    ]);
    // Same mobile was sent but not changed, so only the name is recorded.
    expect(history[1].changes).toEqual([{ field: 'name', from: 'Rakesh', to: 'Rakesh Kumar' }]);
  });

  test('Aadhaar and PAN are masked in history', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner, { aadhaar: AADHAAR });

    const res = await patch(owner, b.id, { aadhaar: null, pan: 'ABCPE1234F' });

    const changes = res.body.data.borrower.history[0].changes;
    expect(changes).toContainEqual({ field: 'aadhaar', from: `XXXX${AADHAAR.slice(-4)}`, to: null });
    expect(changes).toContainEqual({ field: 'pan', from: null, to: 'XXXX234F' });
    expect(JSON.stringify(changes)).not.toContain(AADHAAR);
  });

  test('a PATCH that changes nothing adds no history', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner, { name: 'Rakesh' });

    const res = await patch(owner, b.id, { name: 'Rakesh', aadhaar: null });

    expect(res.status).toBe(200);
    expect(res.body.data.borrower.history).toEqual([]);
  });

  test('GET returns history; list does not', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner, { name: 'Rakesh' });
    await patch(owner, b.id, { name: 'Rakesh K' });

    expect((await get(owner, b.id)).body.data.borrower.history).toHaveLength(1);
    expect((await list(owner)).body.data.items[0].history).toBeUndefined();
  });
});

describe('DELETE /borrowers/:id', () => {
  test('blocked with 409 while a loan is active', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner, { name: 'Rakesh' });
    await giveLoan(owner, b.id, 50000);

    const res = await del(owner, b.id);

    expect(res.status).toBe(409);
    expect(res.body.code).toBe('BORROWER_HAS_ACTIVE_LOANS');
    // Principal + byaj accrued since 1 Nov, in Indian number format.
    expect(res.body.message).toMatch(
      // Paise appear on some days (e.g. ₹51,033.33), so allow decimals.
      /^Rakesh has 1 active loan \(₹5\d,\d{3}(\.\d{1,2})? due\)\. Settle them before deleting\.$/,
    );
    expect(res.body.data.activeCount).toBe(1);
    expect((await get(owner, b.id)).status).toBe(200); // still there
  });

  test('never had a loan: erased, and the Aadhaar can be used again', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner, { aadhaar: AADHAAR });

    const res = await del(owner, b.id);

    expect(res.status).toBe(200);
    expect(res.body.data).toEqual({ result: 'deleted', pastLoans: 0 });
    expect((await get(owner, b.id)).status).toBe(404);
    expect((await list(owner, '?status=deleted')).body.data.items).toHaveLength(0);
    expect((await create(owner, { name: 'New Person', mobile: nextMobile(), aadhaar: AADHAAR })).status).toBe(201);
  });

  test('only closed loans: archived, hidden, history kept', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner, { name: 'Rakesh' });
    const loan = await giveLoan(owner, b.id);
    await closeAllLoans(b.id);

    const res = await del(owner, b.id);

    expect(res.status).toBe(200);
    expect(res.body.data).toEqual({ result: 'archived', pastLoans: 1 });
    expect(res.body.message).toBe('Borrower deleted. Loan history is kept.');
    expect((await get(owner, b.id)).status).toBe(404);
    expect((await list(owner)).body.data.items).toHaveLength(0);
    // The old loan is still readable for reports.
    const old = await api().get(`/api/v1/loans/${loan.id}`).set('Authorization', owner.auth);
    expect(old.status).toBe(200);
  });

  test('a deleted borrower cannot get a new loan, be edited or be deleted again', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner);
    await giveLoan(owner, b.id);
    await closeAllLoans(b.id);
    await del(owner, b.id);

    const loan = await api()
      .post('/api/v1/loans')
      .set('Authorization', owner.auth)
      .send({ borrowerId: b.id, principal: 1000, ratePercent: 2, startDate: '2026-11-01' });
    expect(loan.status).toBe(404);
    expect((await patch(owner, b.id, { name: 'X Y' })).status).toBe(404);
    expect((await del(owner, b.id)).status).toBe(404);
  });

  test("owner B cannot delete owner A's borrower", async () => {
    const a = await registerOwner();
    const bOwner = await registerOwner();
    const b = await createBorrower(a);

    expect((await del(bOwner, b.id)).status).toBe(404);
    expect((await get(a, b.id)).status).toBe(200);
  });
});

describe('deleted list and restore', () => {
  async function deletedBorrower(owner, overrides = {}) {
    const b = await createBorrower(owner, { name: 'Rakesh Kumar', ...overrides });
    await giveLoan(owner, b.id);
    await closeAllLoans(b.id);
    await del(owner, b.id);
    return b;
  }

  test('?status=deleted lists archived borrowers with past loan count', async () => {
    const owner = await registerOwner();
    const b = await deletedBorrower(owner);
    await createBorrower(owner, { name: 'Live One' });

    const res = await list(owner, '?status=deleted');

    expect(res.status).toBe(200);
    expect(res.body.data.items).toHaveLength(1);
    expect(res.body.data.items[0]).toMatchObject({ id: b.id, name: 'Rakesh Kumar', pastLoans: 1 });
    expect(res.body.data.items[0].deletedAt).toBeTruthy();
  });

  test('restore brings the borrower back with new details and history', async () => {
    const owner = await registerOwner();
    const b = await deletedBorrower(owner);
    const newMobile = nextMobile();

    const res = await restore(owner, b.id, { mobile: newMobile });

    expect(res.status).toBe(200);
    expect(res.body.message).toBe('Borrower restored');
    const r = res.body.data.borrower;
    expect(r.mobile).toBe(newMobile);
    expect(r.deletedAt).toBeNull();
    expect(r.history.map((h) => h.action)).toEqual(['restored', 'deleted']);
    expect(r.history[0].changes).toEqual([{ field: 'mobile', from: b.mobile, to: newMobile }]);
    expect((await list(owner)).body.data.items.map((x) => x.id)).toEqual([b.id]);
    // And a new loan can be given again.
    await expect(giveLoan(owner, b.id)).resolves.toBeTruthy();
  });

  test('restore of a live or unknown borrower returns 404', async () => {
    const owner = await registerOwner();
    const live = await createBorrower(owner);
    expect((await restore(owner, live.id)).status).toBe(404);
    expect((await restore(owner, '6744a1f0c2b1a2b3c4d5e6f7')).status).toBe(404);
  });

  test("owner B cannot restore owner A's deleted borrower", async () => {
    const a = await registerOwner();
    const bOwner = await registerOwner();
    const b = await deletedBorrower(a);
    expect((await restore(bOwner, b.id)).status).toBe(404);
  });
});

describe('a deleted person comes back (POST /borrowers)', () => {
  async function deletedBorrower(owner, overrides) {
    const b = await createBorrower(owner, { name: 'Rakesh Kumar', ...overrides });
    await giveLoan(owner, b.id);
    await closeAllLoans(b.id);
    await del(owner, b.id);
    return b;
  }

  test('same Aadhaar: 409 BORROWER_DELETED, cannot add as new', async () => {
    const owner = await registerOwner();
    const old = await deletedBorrower(owner, { aadhaar: AADHAAR });

    const res = await create(owner, {
      name: 'Rakesh K',
      mobile: nextMobile(),
      aadhaar: AADHAAR,
      confirmNew: true, // cannot skip an Aadhaar match
    });

    expect(res.status).toBe(409);
    expect(res.body.code).toBe('BORROWER_DELETED');
    expect(res.body.message).toBe('Rakesh Kumar with this Aadhaar was deleted earlier. Restore them instead.');
    expect(res.body.data).toMatchObject({
      matchedBy: 'aadhaar',
      canAddAsNew: false,
      borrower: { id: old.id, name: 'Rakesh Kumar', pastLoans: 1, aadhaar: `XXXX${AADHAAR.slice(-4)}` },
    });
    expect(JSON.stringify(res.body)).not.toContain(AADHAAR);
  });

  test('same PAN: 409 BORROWER_DELETED', async () => {
    const owner = await registerOwner();
    await deletedBorrower(owner, { pan: 'ABCPE1234F' });

    const res = await create(owner, { name: 'Rakesh', mobile: nextMobile(), pan: 'abcpe1234f' });

    expect(res.status).toBe(409);
    expect(res.body.data.matchedBy).toBe('pan');
  });

  test('same mobile only: 409 that can be skipped with confirmNew', async () => {
    const owner = await registerOwner();
    const old = await deletedBorrower(owner);

    const first = await create(owner, { name: 'Someone Else', mobile: old.mobile });
    expect(first.status).toBe(409);
    expect(first.body.data).toMatchObject({ matchedBy: 'mobile', canAddAsNew: true });

    const second = await create(owner, { name: 'Someone Else', mobile: old.mobile, confirmNew: true });
    expect(second.status).toBe(201);
  });

  test("another owner's deleted borrower is never matched", async () => {
    const a = await registerOwner();
    const bOwner = await registerOwner();
    const old = await deletedBorrower(a, { aadhaar: AADHAAR });

    const res = await create(bOwner, { name: 'Rakesh', mobile: old.mobile, aadhaar: AADHAAR });
    expect(res.status).toBe(201);
  });
});

describe('GET /borrowers/:id pastLoans', () => {
  test('counts loans of any status (used for the delete message)', async () => {
    const owner = await registerOwner();
    const b = await createBorrower(owner);
    expect((await get(owner, b.id)).body.data.borrower.pastLoans).toBe(0);

    await giveLoan(owner, b.id);
    await closeAllLoans(b.id);
    await giveLoan(owner, b.id);

    const res = await get(owner, b.id);
    expect(res.body.data.borrower.pastLoans).toBe(2);
    expect(res.body.data.borrower.loans.activeCount).toBe(1);
  });
});
