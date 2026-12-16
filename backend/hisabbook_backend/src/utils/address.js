/**
 * A borrower's address in a few words for report tables (owner, 16 Dec 2026):
 * the city / village (or the first line when there is none), plus the district when it
 * is a different place. "Rampur, Bareilly". Empty string when nothing is saved.
 */
function shortAddress(address) {
  if (!address) return '';
  const clean = (v) => String(v ?? '').trim().replace(/\s+/g, ' ');
  const place = clean(address.city) || clean(address.line);
  const district = clean(address.district);
  const parts = [place];
  if (district && district.toLowerCase() !== place.toLowerCase()) parts.push(district);
  return parts.filter(Boolean).join(', ');
}

module.exports = { shortAddress };
