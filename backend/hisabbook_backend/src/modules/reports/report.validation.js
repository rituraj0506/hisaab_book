/** Checks shared by the lender's reports and an employee's (/staff/reports). */
const { z } = require('zod');
const { TYPE, AS_OF_TODAY, SHOW } = require('./statement.service');
const { isValidDate, daysBetween } = require('../loans/engine');

const MAX_RANGE_DAYS = 366;
const day = (label) => z.string().refine(isValidDate, `${label}: use a real date, YYYY-MM-DD`);

/** Optional from + to: both or none, from first, at most a year. */
function checkRange(q, ctx) {
  if (!q.from && !q.to) return;
  if (!q.from || !q.to) {
    ctx.addIssue({ code: 'custom', path: ['from'], message: 'Choose the from and to dates' });
    return;
  }
  if (q.from > q.to) ctx.addIssue({ code: 'custom', path: ['to'], message: 'To must be on or after From' });
  else if (daysBetween(q.from, q.to) > MAX_RANGE_DAYS) {
    ctx.addIssue({ code: 'custom', path: ['to'], message: 'Choose at most one year' });
  }
}

/** ?type=&from=&to=&scope=&show= for these report types; `extra` fields are added. */
const statementQueryFor = (types, error, extra = {}) =>
  z
    .object({
      type: z.enum(types, { error }),
      from: day('From').optional(),
      to: day('To').optional(),
      // Interest / penalty reports: open loans only (default) or all (closed too).
      scope: z.enum(['open', 'all'], { error: 'Choose open or all' }).default('open'),
      // Expected repayments (owner, 18 Dec 2026): all, paid (nothing left) or unpaid (something left).
      show: z.enum(Object.values(SHOW), { error: 'Choose all, paid or unpaid' }).default(SHOW.ALL),
      ...extra,
    })
    .superRefine((q, ctx) => {
      // Overdue / interest / penalty: dates optional (none = all time); both or none.
      if (!AS_OF_TODAY.has(q.type) && !q.from && !q.to) {
        ctx.addIssue({ code: 'custom', path: ['from'], message: 'Choose the from and to dates' });
        return;
      }
      checkRange(q, ctx);
    });

module.exports = { TYPE, day, checkRange, statementQueryFor };
