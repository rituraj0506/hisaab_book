/**
 * Loan purpose + vehicle / chassis number (client requirement 11 Dec 2026, Step A —
 * tracker LOAN_PURPOSE_ASSET_TRACKER.md). The number may come 1–2 months after the loan, or
 * never: everything must work without it.
 */
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { addDays } = require('../src/modules/loans/engine');
const Loan = require('../src/modules/loans/loan.model');
const { cleanNumber, showNumber } = require('../src/modules/loans/loan.asset');

beforeAll(startDb);
afterAll(stopDb);
beforeEach(clearDb);

const TODAY = todayInIndia();
const auth = (o) => ({ Authorization: o.auth });

const emi = (borrowerId, extra = {}) => ({
  kind: 'emi',
  borrowerId,
  principal: 60000,
  givenOn: addDays(TODAY, -40),
  interest: { mode: 'rate', ratePercent: 20, ratePer: 'loan' },
  emi: { count: 12, frequency: 'monthly' },
  ...extra,
});
const create = (o, body, key) => {
  const req = api().post('/api/v1/loans').set(auth(o));
  if (key) req.set('Idempotency-Key', key);
  return req.send(body);
};
const patch = (o, id, body) => api().patch(`/api/v1/loans/${id}/asset`).set(auth(o)).send(body);
const getLoan = async (o, id) => (await api().get(`/api/v1/loans/${id}`).set(auth(o))).body.data.loan;
const list = async (o, q) => (await api().get(`/api/v1/loans${q}`).set(auth(o))).body.data.items;

async function setup(name = 'Ramesh') {
  const owner = await registerOwner();
  const borrower = await createBorrower(owner, { name });
  return { owner, borrower };
}

describe('numbers: cleaned for search, tidy to show', () => {
  test.each([
    ['up 32-ab  1234', 'UP32AB1234', 'UP 32 AB 1234'],
    [' UP32AB1234 ', 'UP32AB1234', 'UP32AB1234'],
    ['dl-1c-aa-0001', 'DL1CAA0001', 'DL 1C AA 0001'],
  ])('%s → %s / %s', (typed, key, shown) => {
    expect(cleanNumber(typed)).toBe(key);
    expect(showNumber(typed)).toBe(shown);
  });
});

describe('Give loan with purpose and numbers', () => {
  test('saved and shown; search keys stored', async () => {
    const { owner, borrower } = await setup();
    const res = await create(owner, emi(borrower.id, {
      purpose: 'e_rickshaw',
      asset: { vehicleNumber: 'up 32-ab 1234', chassisNumber: 'mbx123ab456', details: 'Mahindra Treo, battery 51V' },
    }));
    expect(res.status).toBe(201);
    expect(res.body.data.loan).toMatchObject({
      purpose: 'e_rickshaw',
      purposeOther: null,
      asset: { vehicleNumber: 'UP 32 AB 1234', chassisNumber: 'MBX123AB456', details: 'Mahindra Treo, battery 51V' },
      numberPending: false,
    });
    expect(res.body.data.warnings).toEqual([]);
    const saved = await Loan.findById(res.body.data.loan.id).lean();
    expect(saved.asset).toMatchObject({ vehicleKey: 'UP32AB1234', chassisKey: 'MBX123AB456' });
  });

  test('nothing given (old app, quick loan): works exactly as before', async () => {
    const { owner, borrower } = await setup();
    const res = await create(owner, emi(borrower.id));
    expect(res.status).toBe(201);
    expect(res.body.data.loan).toMatchObject({ purpose: null, asset: null, numberPending: false });
  });

  test('"Other" keeps its text; the text is dropped for any other purpose', async () => {
    const { owner, borrower } = await setup();
    const a = (await create(owner, emi(borrower.id, { purpose: 'other', purposeOther: ' Sewing machine ' }))).body.data.loan;
    expect(a).toMatchObject({ purpose: 'other', purposeOther: 'Sewing machine' });
    const b = (await create(owner, emi(borrower.id, { purpose: 'battery', purposeOther: 'ignored' }))).body.data.loan;
    expect(b).toMatchObject({ purpose: 'battery', purposeOther: null });
  });

  test.each([
    ['unknown purpose', { purpose: 'gold' }],
    ['vehicle number with symbols', { asset: { vehicleNumber: 'UP#32' } }],
    ['vehicle number too short', { asset: { vehicleNumber: 'U1' } }],
    ['vehicle number too long', { asset: { vehicleNumber: 'A'.repeat(16) } }],
    ['chassis too short', { asset: { chassisNumber: 'AB12' } }],
    ['details of 201', { asset: { details: 'd'.repeat(201) } }],
    ['other text of 41', { purpose: 'other', purposeOther: 'o'.repeat(41) }],
  ])('%s → 400, nothing saved', async (_l, change) => {
    const { owner, borrower } = await setup();
    const res = await create(owner, emi(borrower.id, change));
    expect(res.status).toBe(400);
    expect(await Loan.countDocuments()).toBe(0);
  });

  test('retry with the same key and the same details replays; a changed number → 409 (BUG-8 still holds)', async () => {
    const { owner, borrower } = await setup();
    const body = emi(borrower.id, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP32AB1234' } });
    expect((await create(owner, body, 'asset-123456789')).status).toBe(201);
    expect((await create(owner, body, 'asset-123456789')).status).toBe(200);
    const changed = emi(borrower.id, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP32AB9999' } });
    expect((await create(owner, changed, 'asset-123456789')).status).toBe(409);
    expect(await Loan.countDocuments()).toBe(1);
  });
});

describe('number pending (the number comes 1–2 months later, or never)', () => {
  test('a vehicle loan without a number is pending; listed and counted; Home shows the count', async () => {
    const { owner, borrower } = await setup();
    const pending = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw' }))).body.data.loan;
    await create(owner, emi(borrower.id, { purpose: 'two_wheeler', asset: { vehicleNumber: 'UP32AB1234' } }));
    await create(owner, emi(borrower.id, { purpose: 'battery' })); // not a vehicle: never pending
    await create(owner, emi(borrower.id));
    expect(pending.numberPending).toBe(true);
    const items = await list(owner, '?numberPending=true');
    expect(items.map((l) => l.id)).toEqual([pending.id]);
    const counts = (await api().get('/api/v1/loans/counts').set(auth(owner))).body.data;
    expect(counts.numberPending).toBe(1);
    const d = (await api().get('/api/v1/dashboard').set(auth(owner))).body.data.dashboard;
    expect(d.numberPending).toBe(1);
  });

  test('never given a number: payments, penalty, settle, statement, collections all work', async () => {
    const { owner, borrower } = await setup();
    const loan = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw', penalty: { amount: 100, graceDays: 0 } }))).body.data.loan;
    const pay = await api().post(`/api/v1/loans/${loan.id}/payments`).set(auth(owner)).send({ mode: 'cash', amount: 6000 });
    expect(pay.status).toBe(201);
    expect((await api().get('/api/v1/collections?view=overdue').set(auth(owner))).status).toBe(200);
    const st = (await api().get(`/api/v1/loans/${loan.id}/statement`).set(auth(owner))).body.data.statement;
    expect(st.loan).toMatchObject({ purpose: 'e_rickshaw', asset: null, numberPending: true });
    expect(st.received.amount).toBe(6000);
    const settle = await api().post(`/api/v1/loans/${loan.id}/settle`).set(auth(owner)).send({ mode: 'cash' });
    expect(settle.status).toBe(201);
    const closed = await getLoan(owner, loan.id);
    expect(closed).toMatchObject({ status: 'closed', numberPending: false }); // closed: no longer "pending"
  });

  test('a validation error on preview never loses the purpose; preview shows warnings too', async () => {
    const { owner, borrower } = await setup();
    await create(owner, emi(borrower.id, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP32AB1234' } }));
    const res = await api().post('/api/v1/loans/preview').set(auth(owner)).send(emi(borrower.id, {
      purpose: 'e_rickshaw', asset: { vehicleNumber: 'up32 ab-1234' },
    }));
    expect(res.status).toBe(200);
    expect(res.body.data.loan.purpose).toBe('e_rickshaw');
    expect(res.body.data.warnings[0]).toMatchObject({ code: 'VEHICLE_NUMBER_IN_USE' });
  });
});

describe('PATCH /loans/:id/asset — add the number later', () => {
  test('adds the number with a history line; money never changes, even if sent', async () => {
    const { owner, borrower } = await setup();
    const loan = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw' }))).body.data.loan;
    await api().post(`/api/v1/loans/${loan.id}/payments`).set(auth(owner)).send({ mode: 'cash', amount: 1234 });
    const before = await getLoan(owner, loan.id);
    const res = await patch(owner, loan.id, {
      vehicleNumber: 'up32ab1234', chassisNumber: 'MBX123AB456',
      principal: 1, interest: { ratePercent: 0 }, status: 'closed', installments: [],
    });
    expect(res.status).toBe(200);
    expect(res.body.message).toBe('Loan details updated');
    const after = res.body.data.loan;
    expect(after).toMatchObject({ asset: { vehicleNumber: 'UP32AB1234', chassisNumber: 'MBX123AB456' }, numberPending: false });
    for (const f of ['principal', 'installmentsTotal', 'interestTotal', 'totalOutstanding', 'paidTotal', 'status', 'payout']) {
      expect([f, after[f]]).toEqual([f, before[f]]);
    }
    expect(after.installments).toEqual(before.installments);
    expect(after.assetHistory[0].changes).toEqual([
      { field: 'vehicleNumber', from: null, to: 'UP32AB1234' },
      { field: 'chassisNumber', from: null, to: 'MBX123AB456' },
    ]);
    // Payments still work after the change.
    const pay = await api().post(`/api/v1/loans/${loan.id}/payments`).set(auth(owner)).send({ mode: 'cash', amount: 100 });
    expect(pay.status).toBe(201);
  });

  test('change and clear: history keeps every step, newest first; same value → nothing changes', async () => {
    const { owner, borrower } = await setup();
    const loan = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP32AB1234' } }))).body.data.loan;
    await patch(owner, loan.id, { vehicleNumber: 'UP32AB9999' });
    const cleared = (await patch(owner, loan.id, { vehicleNumber: null })).body.data.loan;
    expect(cleared).toMatchObject({ asset: null, numberPending: true });
    expect(cleared.assetHistory.map((h) => h.changes[0].to)).toEqual([null, 'UP32AB9999']);
    const same = await patch(owner, loan.id, { purpose: 'e_rickshaw' });
    expect(same.body.message).toBe('Nothing changed');
    expect(same.body.data.loan.assetHistory).toHaveLength(2);
  });

  test('purpose can be set on an old loan; closed loans can be fixed too; cancelled cannot', async () => {
    const { owner, borrower } = await setup();
    const old = (await create(owner, emi(borrower.id))).body.data.loan;
    expect((await patch(owner, old.id, { purpose: 'battery', details: 'Exide 150Ah' })).body.data.loan)
      .toMatchObject({ purpose: 'battery', asset: { details: 'Exide 150Ah' } });
    await api().post(`/api/v1/loans/${old.id}/settle`).set(auth(owner)).send({ mode: 'cash' });
    expect((await patch(owner, old.id, { details: 'Exide 150Ah, serial 77' })).status).toBe(200);
    const c = (await create(owner, emi(borrower.id))).body.data.loan;
    await api().post(`/api/v1/loans/${c.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan' });
    const res = await patch(owner, c.id, { purpose: 'battery' });
    expect(res.status).toBe(409);
    expect(res.body.code).toBe('LOAN_CANCELLED');
  });

  test.each([
    ['nothing', {}],
    ['bad number', { vehicleNumber: 'UP#1' }],
    ['unknown purpose', { purpose: 'gold' }],
  ])('%s → 400', async (_l, body) => {
    const { owner, borrower } = await setup();
    const loan = (await create(owner, emi(borrower.id))).body.data.loan;
    expect((await patch(owner, loan.id, body)).status).toBe(400);
  });

  test('another lender: 404 and nothing changes', async () => {
    const a = await setup();
    const b = await setup();
    const loan = (await create(a.owner, emi(a.borrower.id, { purpose: 'e_rickshaw' }))).body.data.loan;
    expect((await patch(b.owner, loan.id, { vehicleNumber: 'UP32AB1234' })).status).toBe(404);
    expect((await getLoan(a.owner, loan.id)).asset).toBeNull();
  });
});

describe('same number on two open loans: a warning, never a block (owner Q3)', () => {
  test('create, preview and edit warn; a closed loan or another lender never warns', async () => {
    const { owner, borrower } = await setup('Ramesh');
    const first = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP32AB1234', chassisNumber: 'MBX123AB456' } }))).body.data.loan;
    const second = await create(owner, emi(borrower.id, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'up 32 ab 1234' } }));
    expect(second.status).toBe(201);
    expect(second.body.data.warnings).toEqual([expect.objectContaining({
      code: 'VEHICLE_NUMBER_IN_USE',
      message: `Vehicle number UP32AB1234 is already on ${first.loanNumber} of Ramesh.`,
      loanId: first.id,
    })]);
    const third = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw' }))).body.data.loan;
    const edit = await patch(owner, third.id, { chassisNumber: 'mbx 123 ab 456' });
    expect(edit.body.data.warnings[0]).toMatchObject({ code: 'CHASSIS_NUMBER_IN_USE', loanId: first.id });

    const other = await setup();
    const elsewhere = await create(other.owner, emi(other.borrower.id, { asset: { vehicleNumber: 'UP32AB1234' } }));
    expect(elsewhere.body.data.warnings).toEqual([]);
  });
});

describe('search by vehicle / chassis number', () => {
  test('loans list, collections and borrower list find it by any part, spacing or case', async () => {
    const { owner, borrower } = await setup('Sita');
    const other = await createBorrower(owner, { name: 'Gita' });
    const loan = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP 32 AB 1234', chassisNumber: 'MBX123AB456' } }))).body.data.loan;
    await create(owner, emi(other.id));
    for (const q of ['up32ab', '32-ab 12', 'UP 32 AB 1234', '1234', 'ab456', 'mbx 123']) {
      const items = await list(owner, `?search=${encodeURIComponent(q)}`);
      expect([q, items.map((l) => l.id)]).toEqual([q, [loan.id]]);
    }
    const coll = (await api().get(`/api/v1/collections?view=overdue&search=${encodeURIComponent('up 32ab')}`).set(auth(owner))).body.data;
    expect(coll.items.map((i) => i.loan.id)).toEqual([loan.id]);
    const borrowers = (await api().get(`/api/v1/borrowers?search=${encodeURIComponent('32ab1234')}`).set(auth(owner))).body.data.items;
    expect(borrowers.map((b) => b.name)).toEqual(['Sita']);
    const all = (await api().get('/api/v1/borrowers').set(auth(owner))).body.data.items;
    expect(all.find((b) => b.name === 'Sita').vehicleNumbers).toEqual(['UP 32 AB 1234', 'MBX123AB456']);
    expect(all.find((b) => b.name === 'Gita').vehicleNumbers).toEqual([]);
  });

  test('a cancelled loan\'s number is not searched; a closed loan\'s still is', async () => {
    const { owner, borrower } = await setup();
    const c = (await create(owner, emi(borrower.id, { asset: { vehicleNumber: 'HR26AA0001' } }))).body.data.loan;
    await api().post(`/api/v1/loans/${c.id}/cancel`).set(auth(owner)).send({ reason: 'Wrong loan' });
    const borrowers = (await api().get('/api/v1/borrowers?search=HR26AA0001').set(auth(owner))).body.data.items;
    expect(borrowers).toHaveLength(0);
    const closed = (await create(owner, emi(borrower.id, { asset: { vehicleNumber: 'HR26BB0002' } }))).body.data.loan;
    await api().post(`/api/v1/loans/${closed.id}/settle`).set(auth(owner)).send({ mode: 'cash' });
    expect((await api().get('/api/v1/borrowers?search=HR26BB').set(auth(owner))).body.data.items).toHaveLength(1);
  });

  test('a 1-letter search does not match every number', async () => {
    const { owner, borrower } = await setup('Zed');
    await create(owner, emi(borrower.id, { asset: { vehicleNumber: 'UP32AB1234' } }));
    expect(await list(owner, '?search=U')).toHaveLength(0);
  });
});

// Step C — reports carry what the loan was for and its vehicle number.
describe('reports: purpose and vehicle number on every row', () => {
  test('collection, lent, overdue, expected, interest and penalty rows; old loans give nulls', async () => {
    const { owner, borrower } = await setup('Ramesh');
    const withNo = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw', asset: { vehicleNumber: 'UP32AB1234' }, penalty: { amount: 50, graceDays: 0 } }))).body.data.loan;
    const pending = (await create(owner, emi(borrower.id, { purpose: 'e_rickshaw', penalty: { amount: 50, graceDays: 0 } }))).body.data.loan;
    const old = (await create(owner, emi(borrower.id, { penalty: { amount: 50, graceDays: 0 } }))).body.data.loan;
    for (const l of [withNo, pending, old]) {
      await api().post(`/api/v1/loans/${l.id}/payments`).set(auth(owner)).send({ mode: 'cash', amount: 100 });
    }
    const from = addDays(TODAY, -60);
    const get = async (q) => (await api().get(`/api/v1/reports/statement?${q}`).set(auth(owner))).body.data.statement;
    const reports = {
      collection: await get(`type=collection&from=${from}&to=${TODAY}`),
      lent: await get(`type=lent&from=${from}&to=${TODAY}`),
      overdue: await get('type=overdue'),
      expected: await get(`type=expected&from=${from}&to=${TODAY}`),
      interest: await get('type=interest'),
      penalty: await get('type=penalty'),
    };
    for (const [type, r] of Object.entries(reports)) {
      const row = (n) => r.rows.find((x) => x.loanNumber === n);
      expect([type, row(withNo.loanNumber)]).toEqual([type, expect.objectContaining({ purpose: 'e_rickshaw', vehicleNumber: 'UP32AB1234' })]);
      expect([type, row(pending.loanNumber)]).toEqual([type, expect.objectContaining({ purpose: 'e_rickshaw', vehicleNumber: null })]);
      expect([type, row(old.loanNumber)]).toEqual([type, expect.objectContaining({ purpose: null, vehicleNumber: null })]);
    }
  }, 180000);
});
