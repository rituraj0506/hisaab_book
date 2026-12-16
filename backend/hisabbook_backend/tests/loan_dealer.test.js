/**
 * "Assigned to" (dealer) on loans, report filter by dealer, and the short address in reports
 * (client requirement, 16 Dec 2026).
 */
const { dealerName, dealerKey } = require('../src/modules/loans/loan.dealer');
const { shortAddress } = require('../src/utils/address');
const { addDays } = require('../src/modules/loans/engine');
const { todayInIndia } = require('../src/modules/loans/loan.validation');
const { startDb, stopDb, clearDb, api, registerOwner, createBorrower } = require('./helpers');

describe('helpers', () => {
  test('dealer name is tidied; the key ignores case and spacing', () => {
    expect(dealerName('  Sharma   Motors ')).toBe('Sharma Motors');
    expect(dealerKey('  SHARMA   motors ')).toBe('sharma motors');
  });

  test.each([
    [{ line: 'House 12', city: 'Rampur', district: 'Bareilly' }, 'Rampur, Bareilly'],
    [{ city: 'Rampur', district: 'rampur' }, 'Rampur'], // same place once
    [{ line: 'Ward 4,  Main Road' }, 'Ward 4, Main Road'], // no city: the first line
    [{ district: 'Bareilly' }, 'Bareilly'],
    [{}, ''],
    [null, ''],
  ])('short address %j → "%s"', (address, expected) => {
    expect(shortAddress(address)).toBe(expected);
  });
});

describe('API', () => {
  beforeAll(startDb);
  afterAll(stopDb);
  beforeEach(clearDb);

  const TODAY = todayInIndia();

  /** ₹10,000 at 12% on the loan, 10 monthly EMIs, given `daysAgo` days ago. */
  const loan = (borrowerId, extra = {}, daysAgo = 0) => ({
    kind: 'emi',
    borrowerId,
    principal: 10000,
    givenOn: addDays(TODAY, -daysAgo),
    interest: { mode: 'rate', method: 'flat', ratePercent: 12, ratePer: 'loan' },
    emi: { count: 10, frequency: 'monthly' },
    ...extra,
  });

  const get = (owner, path) => api().get(`/api/v1${path}`).set('Authorization', owner.auth);
  const create = (owner, body) => api().post('/api/v1/loans').set('Authorization', owner.auth).send(body);
  const q = encodeURIComponent;

  async function setup() {
    const owner = await registerOwner();
    const ram = await createBorrower(owner, { name: 'Ram', address: { line: 'House 12', city: 'Rampur', district: 'Bareilly' } });
    const shyam = await createBorrower(owner, { name: 'Shyam' });
    return { owner, ram, shyam };
  }

  test('a new loan is the lender\'s own unless a dealer is typed; the name is tidied', async () => {
    const { owner, ram } = await setup();
    const own = await create(owner, loan(ram.id));
    expect(own.status).toBe(201);
    expect(own.body.data.loan.assignedTo).toBeNull();

    const blank = await create(owner, loan(ram.id, { assignedTo: '   ' }));
    expect(blank.body.data.loan.assignedTo).toBeNull();

    const dealer = await create(owner, loan(ram.id, { assignedTo: '  Sharma   Motors ' }));
    expect(dealer.body.data.loan.assignedTo).toBe('Sharma Motors');
    const got = await get(owner, `/loans/${dealer.body.data.loan.id}`);
    expect(got.body.data.loan.assignedTo).toBe('Sharma Motors');
  });

  test('preview shows the dealer too', async () => {
    const { owner, ram } = await setup();
    const res = await api().post('/api/v1/loans/preview').set('Authorization', owner.auth)
      .send(loan(ram.id, { assignedTo: 'Sharma Motors' }));
    expect(res.body.data.loan.assignedTo).toBe('Sharma Motors');
  });

  test('a dealer name longer than 60 letters is refused', async () => {
    const { owner, ram } = await setup();
    const res = await create(owner, loan(ram.id, { assignedTo: 'x'.repeat(61) }));
    expect(res.status).toBe(400);
  });

  test('the dealer can be corrected later, with a history line; money untouched', async () => {
    const { owner, ram } = await setup();
    const made = (await create(owner, loan(ram.id, { assignedTo: 'Sharma Motor' }))).body.data.loan;
    const patch = (body) => api().patch(`/api/v1/loans/${made.id}/asset`).set('Authorization', owner.auth).send(body);

    const fixed = await patch({ assignedTo: 'Sharma Motors' });
    expect(fixed.status).toBe(200);
    expect(fixed.body.data.loan.assignedTo).toBe('Sharma Motors');
    expect(fixed.body.data.loan.installmentAmount).toBe(made.installmentAmount);
    expect(fixed.body.data.loan.assetHistory[0].changes).toEqual([
      { field: 'assignedTo', from: 'Sharma Motor', to: 'Sharma Motors' },
    ]);

    const own = await patch({ assignedTo: null });
    expect(own.body.data.loan.assignedTo).toBeNull();
    const list = await get(owner, `/loans?assignedTo=self`);
    expect(list.body.data.items.map((l) => l.id)).toContain(made.id);
  });

  test('loans list: filter by dealer (any case / spacing) or own loans', async () => {
    const { owner, ram, shyam } = await setup();
    const a = (await create(owner, loan(ram.id, { assignedTo: 'Sharma Motors' }))).body.data.loan;
    const b = (await create(owner, loan(shyam.id, { assignedTo: 'sharma  MOTORS' }))).body.data.loan;
    const c = (await create(owner, loan(shyam.id, { assignedTo: 'Gupta Auto' }))).body.data.loan;
    const own = (await create(owner, loan(ram.id))).body.data.loan;

    const ids = async (value) =>
      (await get(owner, `/loans?assignedTo=${q(value)}`)).body.data.items.map((l) => l.id).sort();
    expect(await ids(' Sharma motors ')).toEqual([a.id, b.id].sort());
    expect(await ids('Gupta Auto')).toEqual([c.id]);
    expect(await ids('self')).toEqual([own.id]);
    expect(await ids('Nobody')).toEqual([]);
  });

  test('dealers used: one per name (any case), latest spelling, A–Z, with loan counts', async () => {
    const { owner, ram } = await setup();
    await create(owner, loan(ram.id, { assignedTo: 'sharma motors' }));
    await create(owner, loan(ram.id, { assignedTo: 'Sharma Motors' }));
    await create(owner, loan(ram.id, { assignedTo: 'Gupta Auto' }));
    await create(owner, loan(ram.id));

    const res = await get(owner, '/loans/dealers');
    expect(res.status).toBe(200);
    expect(res.body.data.dealers).toEqual([
      { name: 'Gupta Auto', loans: 1 },
      { name: 'Sharma Motors', loans: 2 },
    ]);
  });

  test('lent report: dealer filter, Assigned to and short address in every row', async () => {
    const { owner, ram, shyam } = await setup();
    await create(owner, loan(ram.id, { assignedTo: 'Sharma Motors' }));
    await create(owner, loan(shyam.id));

    const all = await get(owner, `/reports/statement?type=lent&from=${TODAY}&to=${TODAY}`);
    expect(all.body.data.statement.rows).toHaveLength(2);
    const ramRow = all.body.data.statement.rows.find((r) => r.borrower === 'Ram');
    expect(ramRow).toMatchObject({ assignedTo: 'Sharma Motors', address: 'Rampur, Bareilly' });
    expect(all.body.data.statement.rows.find((r) => r.borrower === 'Shyam')).toMatchObject({ assignedTo: null, address: '' });

    const one = await get(owner, `/reports/statement?type=lent&from=${TODAY}&to=${TODAY}&assignedTo=${q('sharma motors')}`);
    const st = one.body.data.statement;
    expect(st.rows.map((r) => r.borrower)).toEqual(['Ram']);
    expect(st.totals).toMatchObject({ count: 1, principal: 10000 });
    expect(st.assignedTo).toBe('sharma motors');

    const own = await get(owner, `/reports/statement?type=lent&from=${TODAY}&to=${TODAY}&assignedTo=self`);
    expect(own.body.data.statement.rows.map((r) => r.borrower)).toEqual(['Shyam']);
  });

  test('collection report: only payments on the dealer\'s loans', async () => {
    const { owner, ram, shyam } = await setup();
    const a = (await create(owner, loan(ram.id, { assignedTo: 'Sharma Motors' }))).body.data.loan;
    const b = (await create(owner, loan(shyam.id))).body.data.loan;
    for (const l of [a, b]) {
      await api().post(`/api/v1/loans/${l.id}/payments`).set('Authorization', owner.auth).send({ amount: 500, mode: 'cash' });
    }
    const res = await get(owner, `/reports/statement?type=collection&from=${TODAY}&to=${TODAY}&assignedTo=${q('Sharma Motors')}`);
    const st = res.body.data.statement;
    expect(st.rows).toHaveLength(1);
    expect(st.rows[0]).toMatchObject({ borrower: 'Ram', assignedTo: 'Sharma Motors', address: 'Rampur, Bareilly' });
    expect(st.totals.amount).toBe(500);
  });

  test('expected, interest and overdue reports follow the filter and carry the columns', async () => {
    const { owner, ram, shyam } = await setup();
    await create(owner, loan(ram.id, { assignedTo: 'Sharma Motors' }, 70)); // 2 EMIs late
    await create(owner, loan(shyam.id, {}, 70));

    const from = addDays(TODAY, -70);
    for (const path of [
      `/reports/statement?type=expected&from=${from}&to=${TODAY}`,
      '/reports/statement?type=interest',
      '/reports/statement?type=overdue',
    ]) {
      const all = (await get(owner, path)).body.data.statement.rows;
      expect([path, new Set(all.map((r) => r.borrower)).size]).toEqual([path, 2]);
      const res = await get(owner, `${path}&assignedTo=${q('Sharma Motors')}`);
      expect([path, res.status]).toEqual([path, 200]);
      const rows = res.body.data.statement.rows;
      expect([path, rows.length > 0]).toEqual([path, true]);
      for (const r of rows) {
        expect([path, r.borrower, r.assignedTo, r.address]).toEqual([path, 'Ram', 'Sharma Motors', 'Rampur, Bareilly']);
      }
    }
  });

  test('risk (PAR): the dealer filter narrows book, buckets and list; loans carry the address', async () => {
    const { owner, ram, shyam } = await setup();
    await create(owner, loan(ram.id, { assignedTo: 'Sharma Motors' }, 70));
    await create(owner, loan(shyam.id, {}, 70));
    await create(owner, loan(shyam.id, {}, 0)); // not late

    const all = (await get(owner, '/reports/par')).body.data.par;
    expect(all.loanBook.count).toBe(3);

    const par = (await get(owner, `/reports/par?assignedTo=${q('Sharma Motors')}`)).body.data.par;
    expect(par.loanBook.count).toBe(1);
    expect(par.assignedTo).toBe('Sharma Motors');
    expect(par.items).toHaveLength(1);
    expect(par.items[0].loan).toMatchObject({ assignedTo: 'Sharma Motors', borrower: { name: 'Ram', address: 'Rampur, Bareilly' } });
    expect(par.buckets.reduce((t, b) => t + b.count, 0)).toBe(1);

    const own = (await get(owner, '/reports/par?assignedTo=self')).body.data.par;
    expect(own.loanBook.count).toBe(2);
  });

  test('collections screen is unchanged: no address loaded there', async () => {
    const { owner, ram } = await setup();
    await create(owner, loan(ram.id, {}, 70));
    const res = await get(owner, '/collections?view=overdue');
    expect(res.status).toBe(200);
    for (const item of res.body.data.items) expect(item.loan.borrower.address).toBeUndefined();
  });
});
