/**
 * Module 2 (borrowers) — deeper checks on top of borrower.test.js and borrower_manage.test.js:
 * every input rule, Hindi names, history limit, money summary, other lenders on every route,
 * and a delete racing a new loan.
 */
const { startDb, stopDb, clearDb, api, nextMobile, registerOwner, validAadhaar, createBorrower } = require('./helpers');
const Borrower = require('../src/modules/borrowers/borrower.model');
const Loan = require('../src/modules/loans/loan.model');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const create = (o, body) => api().post('/api/v1/borrowers').set('Authorization', o.auth).send(body);
const get = (o, id, path = '') => api().get(`/api/v1/borrowers/${id}${path}`).set('Authorization', o.auth);
const patch = (o, id, body) => api().patch(`/api/v1/borrowers/${id}`).set('Authorization', o.auth).send(body);
const del = (o, id) => api().delete(`/api/v1/borrowers/${id}`).set('Authorization', o.auth);
const list = (o, q = '') => api().get(`/api/v1/borrowers${q}`).set('Authorization', o.auth);

const emi = (borrowerId, principal = 10000) => ({
  kind: 'emi',
  borrowerId,
  principal,
  givenOn: '2026-11-01',
  interest: { mode: 'rate', ratePercent: 12, ratePer: 'loan' },
  emi: { count: 10, frequency: 'monthly' },
});
const giveLoan = async (o, borrowerId, principal) => {
  const res = await api().post('/api/v1/loans').set('Authorization', o.auth).send(emi(borrowerId, principal));
  if (res.status !== 201) throw new Error(`loan ${res.status} ${JSON.stringify(res.body)}`);
  return res.body.data.loan;
};

describe('add: input rules', () => {
  test.each([
    ['name of 1 letter', { name: 'R' }],
    ['name of spaces', { name: '   ' }],
    ['name of 101', { name: 'n'.repeat(101) }],
    ['no mobile', { mobile: undefined }],
    ['mobile starting with 5', { mobile: '5876543210' }],
    ['Aadhaar of 11 digits', { aadhaar: '23456789012' }],
    ['Aadhaar starting with 1', { aadhaar: '123456789012' }],
    ['Aadhaar with a wrong check digit', { aadhaar: `${validAadhaar('23456789012').slice(0, 11)}${(Number(validAadhaar('23456789012')[11]) + 1) % 10}` }],
    ['PAN too short', { pan: 'ABCP1234F' }],
    ['PAN with a wrong 4th letter', { pan: 'ABCXE1234F' }],
    ['pincode starting with 0', { address: { pincode: '012345' } }],
    ['pincode of 5', { address: { pincode: '45201' } }],
    ['address line of 201', { address: { line: 'a'.repeat(201) } }],
    ['notes of 501', { notes: 'x'.repeat(501) }],
    ['confirmNew not true/false', { confirmNew: 'yes' }],
  ])('%s → 400', async (_l, change) => {
    const o = await registerOwner();
    const body = { name: 'Rakesh Kumar', mobile: nextMobile(), ...change };
    const res = await create(o, body);
    expect(res.status).toBe(400);
    expect(await Borrower.countDocuments()).toBe(0);
  });

  // BUG-4 (fixed): a letter in the Aadhaar used to crash the check-digit code → 500.
  test.each([
    ['Aadhaar with a letter at the end', '23456789012A'],
    ['Aadhaar with a letter inside', '2345678A9012'],
    ['Aadhaar of 12 letters', 'ABCDEFGHIJKL'],
  ])('%s → 400 (BUG-4)', async (_l, aadhaar) => {
    const o = await registerOwner();
    const res = await create(o, { name: 'Rakesh', mobile: nextMobile(), aadhaar });
    expect(res.status).toBe(400);
    const b = await createBorrower(o);
    expect((await patch(o, b.id, { aadhaar })).status).toBe(400);
  });

  test('PAN in small letters with spaces is cleaned; Aadhaar with dashes too', async () => {
    const o = await registerOwner();
    const a = validAadhaar('34567890123');
    const res = await create(o, {
      name: 'Rakesh', mobile: nextMobile(), pan: 'abcpe 1234f', aadhaar: `${a.slice(0, 4)}-${a.slice(4, 8)}-${a.slice(8)}`,
    });
    expect(res.status).toBe(201);
    expect(res.body.data.borrower).toMatchObject({ pan: 'ABCPE1234F', aadhaar: a });
  });

  test('Hindi names are kept as typed and can be searched', async () => {
    const o = await registerOwner();
    const res = await create(o, { name: 'रमेश कुमार', mobile: nextMobile(), address: { city: 'इंदौर' } });
    expect(res.status).toBe(201);
    expect(res.body.data.borrower.name).toBe('रमेश कुमार');
    const found = await list(o, `?search=${encodeURIComponent('रमेश')}`);
    expect(found.body.data.items.map((b) => b.name)).toEqual(['रमेश कुमार']);
    const byCity = await list(o, `?search=${encodeURIComponent('इंदौर')}`);
    expect(byCity.body.data.items).toHaveLength(1);
  });

  test('two active borrowers may share a mobile (family members)', async () => {
    const o = await registerOwner();
    const mobile = nextMobile();
    expect((await create(o, { name: 'Ramesh', mobile })).status).toBe(201);
    expect((await create(o, { name: 'Sita', mobile })).status).toBe(201);
  });

  test('Aadhaar already used by an active borrower → 409 and nothing added', async () => {
    const o = await registerOwner();
    const aadhaar = validAadhaar('45678901234');
    await createBorrower(o, { aadhaar });
    const res = await create(o, { name: 'Other', mobile: nextMobile(), aadhaar });
    expect(res.status).toBe(409);
    expect(await Borrower.countDocuments()).toBe(1);
  });

  test('a script-looking name is stored as plain text, not run', async () => {
    const o = await registerOwner();
    const res = await create(o, { name: '<b>Ram</b>"; drop', mobile: nextMobile() });
    expect(res.status).toBe(201);
    expect(res.body.data.borrower.name).toBe('<b>Ram</b>"; drop');
  });

  test('search with a $ or { does not turn into a database query', async () => {
    const o = await registerOwner();
    await createBorrower(o, { name: 'Ramesh' });
    for (const q of ['{"$ne":null}', '$where', '.*', '[a-z]']) {
      const res = await list(o, `?search=${encodeURIComponent(q)}`);
      expect(res.status).toBe(200);
      expect(res.body.data.items).toHaveLength(0);
    }
    // "search[$ne]=x" is not read as an object: it is an unknown name, so no search at all.
    const res = await api().get('/api/v1/borrowers?search[$ne]=x').set('Authorization', o.auth);
    expect(res.status).toBe(200);
    expect(res.body.data.items).toHaveLength(1);
  });
});

describe('list and profile', () => {
  test('loan summary: active count and money still due, closed loans left out', async () => {
    const o = await registerOwner();
    const b = await createBorrower(o);
    const l1 = await giveLoan(o, b.id, 10000);
    await giveLoan(o, b.id, 20000);
    await Loan.updateOne({ _id: l1.id }, { status: 'closed' });
    const one = await get(o, b.id);
    expect(one.body.data.borrower.loans.activeCount).toBe(1);
    expect(one.body.data.borrower.loans.totalOutstanding).toBeGreaterThan(20000); // principal + interest
    expect(one.body.data.borrower.pastLoans).toBe(2);
    const rows = await list(o);
    expect(rows.body.data.items[0].loans).toEqual(one.body.data.borrower.loans);
  });

  test('empty search and limit edges', async () => {
    const o = await registerOwner();
    await createBorrower(o);
    expect((await list(o, '?search=')).body.data.items).toHaveLength(1);
    expect((await list(o, '?search=%20%20')).body.data.items).toHaveLength(1);
    expect((await list(o, '?limit=0')).status).toBe(400);
    expect((await list(o, '?limit=abc')).status).toBe(400);
    expect((await list(o, '?cursor=nonsense')).status).toBe(400);
    expect((await list(o, '?status=all')).status).toBe(400);
  });

  test("another lender's id as cursor shows nothing of theirs", async () => {
    const a = await registerOwner();
    const b = await registerOwner();
    const theirs = await createBorrower(b, { name: 'Their Person' });
    await createBorrower(a, { name: 'Mine' });
    const res = await list(a, `?cursor=${theirs.id}`);
    expect(JSON.stringify(res.body)).not.toContain('Their Person');
  });

  test("another lender: 404 on profile, loans, statement, edit, delete, restore", async () => {
    const a = await registerOwner();
    const b = await registerOwner();
    const theirs = await createBorrower(b);
    await giveLoan(b, theirs.id);
    expect((await get(a, theirs.id)).status).toBe(404);
    expect((await get(a, theirs.id, '/loans')).status).toBe(404);
    expect((await get(a, theirs.id, '/statement')).status).toBe(404);
    expect((await patch(a, theirs.id, { name: 'Hacked' })).status).toBe(404);
    expect((await del(a, theirs.id)).status).toBe(404);
    const r = await api().post(`/api/v1/borrowers/${theirs.id}/restore`).set('Authorization', a.auth).send({});
    expect(r.status).toBe(404);
    const still = await Borrower.findById(theirs.id).lean();
    expect(still.name).not.toBe('Hacked');
    expect(still.archivedAt).toBeNull();
  });

  test('history keeps the newest 50 changes', async () => {
    const o = await registerOwner();
    const b = await createBorrower(o);
    for (let i = 0; i < 55; i += 1) {
      expect((await patch(o, b.id, { notes: `note ${i}` })).status).toBe(200);
    }
    const res = await get(o, b.id);
    const h = res.body.data.borrower.history;
    expect(h).toHaveLength(50);
    expect(h[0].changes[0].to).toBe('note 54'); // newest first
  }, 180000);
});

describe('edit', () => {
  test('cannot edit into bad values; nothing changes', async () => {
    const o = await registerOwner();
    const b = await createBorrower(o, { name: 'Ramesh' });
    for (const body of [{ name: 'R' }, { mobile: '123' }, { aadhaar: '111111111111' }, { pan: 'X' }, { address: { pincode: '1' } }]) {
      expect((await patch(o, b.id, body)).status).toBe(400);
    }
    expect((await Borrower.findById(b.id).lean()).name).toBe('Ramesh');
  });

  test('ownerId, archivedAt or history in an edit are ignored', async () => {
    const o = await registerOwner();
    const other = await registerOwner();
    const b = await createBorrower(o);
    const res = await patch(o, b.id, {
      name: 'Ramesh K', ownerId: other.user.id, archivedAt: new Date().toISOString(), history: [],
    });
    expect(res.status).toBe(200);
    const saved = await Borrower.findById(b.id).lean();
    expect(String(saved.ownerId)).toBe(o.user.id);
    expect(saved.archivedAt).toBeNull();
  });

  test('removing the whole address with null', async () => {
    const o = await registerOwner();
    const b = await createBorrower(o, { address: { city: 'Indore', pincode: '452001' } });
    const res = await patch(o, b.id, { address: null });
    expect(res.status).toBe(200);
    expect(res.body.data.borrower.address).toBeNull();
  });
});

describe('delete', () => {
  test('a borrower with a cancelled loan is hidden, not erased', async () => {
    const o = await registerOwner();
    const b = await createBorrower(o);
    const l = await giveLoan(o, b.id);
    await Loan.updateOne({ _id: l.id }, { status: 'cancelled' });
    const res = await del(o, b.id);
    expect(res.status).toBe(200);
    expect(await Borrower.countDocuments({ _id: b.id })).toBe(1);
  });

  test('delete twice: second is 404', async () => {
    const o = await registerOwner();
    const b = await createBorrower(o);
    expect((await del(o, b.id)).status).toBe(200);
    expect((await del(o, b.id)).status).toBe(404);
  });

  // BUG-5 (fixed): delete checked "no loans", then erased / hid the borrower; a loan made
  // in between was left without its borrower. Now both stamp the borrower record.
  test('delete and a new loan at the same moment never leave a loan without its borrower (BUG-5)', async () => {
    const o = await registerOwner();
    for (let i = 0; i < 10; i += 1) {
      const b = await createBorrower(o);
      await Promise.all([
        del(o, b.id),
        api().post('/api/v1/loans').set('Authorization', o.auth).send(emi(b.id)),
      ]);
      const loans = await Loan.find({ borrowerId: b.id, status: 'active' }).lean();
      const borrower = await Borrower.findById(b.id).lean();
      if (loans.length) {
        // A loan was made: the borrower must still be there and not hidden.
        expect(borrower).not.toBeNull();
        expect(borrower.archivedAt).toBeNull();
      }
    }
  }, 180000);

  test('same race for a borrower with only closed loans (hide instead of erase)', async () => {
    const o = await registerOwner();
    for (let i = 0; i < 10; i += 1) {
      const b = await createBorrower(o);
      const old = await giveLoan(o, b.id);
      await Loan.updateOne({ _id: old.id }, { status: 'closed' });
      await Promise.all([
        del(o, b.id),
        api().post('/api/v1/loans').set('Authorization', o.auth).send(emi(b.id)),
      ]);
      const active = await Loan.countDocuments({ borrowerId: b.id, status: 'active' });
      const borrower = await Borrower.findById(b.id).lean();
      if (active) expect(borrower.archivedAt).toBeNull();
    }
  }, 180000);

  test('borrower deleted just before the loan is stamped: loan taken back, nothing in the ledger, 404', async () => {
    const borrowerRepository = require('../src/modules/borrowers/borrower.repository');
    const Transaction = require('../src/modules/transactions/transaction.model');
    const o = await registerOwner();
    const b = await createBorrower(o);
    const spy = jest.spyOn(borrowerRepository, 'stampLoan').mockResolvedValueOnce(false);
    const res = await api().post('/api/v1/loans').set('Authorization', o.auth).send(emi(b.id));
    spy.mockRestore();
    expect(res.status).toBe(404);
    expect(await Loan.countDocuments({ borrowerId: b.id })).toBe(0);
    expect(await Transaction.countDocuments({ borrowerId: b.id })).toBe(0);
  });

  test('a loan stamped while delete was checking: delete says "try again", borrower and loan stay', async () => {
    const borrowerRepository = require('../src/modules/borrowers/borrower.repository');
    const o = await registerOwner();
    const b = await createBorrower(o);
    const real = borrowerRepository.hardDelete;
    const spy = jest.spyOn(borrowerRepository, 'hardDelete').mockImplementationOnce(async (...args) => {
      await borrowerRepository.stampLoan(o.user.id, b.id); // a loan lands right now
      return real.apply(borrowerRepository, args);
    });
    const res = await del(o, b.id);
    spy.mockRestore();
    expect(res.status).toBe(409);
    expect(res.body.code).toBe('BORROWER_CHANGED');
    expect(res.body.message).toBe('A loan was just added for Rakesh Kumar. Check and try again.');
    expect(await Borrower.countDocuments({ _id: b.id, archivedAt: null })).toBe(1);
  });

  test('older borrowers (no stamp yet) can still be deleted and get loans', async () => {
    const o = await registerOwner();
    const a = await createBorrower(o);
    const b = await createBorrower(o);
    await Borrower.updateMany({}, { $unset: { loanSeq: 1 } });
    expect((await del(o, a.id)).status).toBe(200);
    await giveLoan(o, b.id);
    expect((await Borrower.findById(b.id).lean()).loanSeq).toBe(1);
  });
});
