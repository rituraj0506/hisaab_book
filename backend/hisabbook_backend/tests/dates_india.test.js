/**
 * Module 13 (whole app) — dates are India dates. "Today" and every date shown from a moment
 * in time use Asia/Kolkata, never the server's UTC day (see BUG-10).
 */
const fs = require('fs');
const path = require('path');
const { todayInIndia, indiaDate } = require('../src/modules/loans/loan.validation');

describe('indiaDate', () => {
  test.each([
    ['2026-12-07T18:29:59.999Z', '2026-12-07'], // 11:59:59 pm in India
    ['2026-12-07T18:30:00.000Z', '2026-12-08'], // midnight in India
    ['2026-12-07T23:00:00.000Z', '2026-12-08'], // 4:30 am in India
    ['2026-12-31T18:30:00.000Z', '2027-01-01'], // new year in India first
    ['2028-02-28T18:30:00.000Z', '2028-02-29'], // leap day
    ['2027-02-28T18:30:00.000Z', '2027-03-01'], // no leap day
  ])('%s is %s in India', (moment, day) => {
    expect(indiaDate(new Date(moment))).toBe(day);
  });

  test('today is the India date of now', () => {
    const before = indiaDate(new Date());
    const today = todayInIndia();
    const after = indiaDate(new Date());
    expect([before, after]).toContain(today);
    expect(today).toMatch(/^\d{4}-\d{2}-\d{2}$/);
  });
});

describe('no UTC "today" in the server code', () => {
  /** Every .js file under src. */
  function files(dir) {
    return fs.readdirSync(dir, { withFileTypes: true }).flatMap((e) => {
      const p = path.join(dir, e.name);
      if (e.isDirectory()) return files(p);
      return e.name.endsWith('.js') ? [p] : [];
    });
  }

  test('nobody turns "now" into a date with toISOString / getUTC* (use todayInIndia / indiaDate)', () => {
    const bad = [
      /new Date\(\)\.toISOString\(\)/,
      /new Date\(\)\.getUTC(Date|Month|FullYear)\(\)/,
      /Date\.now\(\)\)\.toISOString\(\)/,
    ];
    const hits = [];
    for (const f of files(path.join(__dirname, '../src'))) {
      const src = fs.readFileSync(f, 'utf8');
      for (const re of bad) if (re.test(src)) hits.push(`${path.relative(path.join(__dirname, '..'), f)}: ${re}`);
    }
    expect(hits).toEqual([]);
  });
});
