const {HttpsError} = require('firebase-functions/v2/https');
const {rateCard, rateOverride, extras} = require('./schema');

/// The rate for one approved damage: the inspector's most specific custom
/// rate (own name and element > own name > element > type, '*' = any),
/// else the card's rate for the type. Mirrors RateCard.rateFor in the app.
function resolveRate(card, overrides, it) {
  let best = null;
  let bestScore = -1;
  for (const o of overrides) {
    if (o.currency !== card.currency || o.category !== it.type) continue;
    if (o.element !== '*' && o.element !== it.component) continue;
    if (o.name !== '*' && o.name.toLowerCase() !== it.label.toLowerCase()) continue;
    const score = (o.element !== '*' ? 1 : 0) + (o.name !== '*' ? 2 : 0);
    if (score > bestScore) {
      best = o;
      bestScore = score;
    }
  }
  if (best) return {label: best.label, unit: best.unit, unitRate: best.unitRate};
  return card.items[it.type] ?? null;
}

/// Prices every approved damage with the rate card: one line each, then
/// mobilization, the inspection's additional costs, overhead and tax once
/// over the subtotal. Amounts are rounded to the currency's minor units.
function estimateCost(data, version, currency, review, additionalCosts, overrideDocs = []) {
  const parsed = rateCard.safeParse(data);
  if (!parsed.success || parsed.data.version !== version || parsed.data.currency !== currency) {
    throw new HttpsError('failed-precondition', 'The selected rate card is invalid.');
  }
  const card = parsed.data;
  const overrides = overrideDocs.map(o => rateOverride.safeParse(o)).filter(r => r.success).map(r => r.data);
  const scale = 10 ** card.minorUnits;
  function round(value) {
    const minor = Math.round(value * scale);
    if (!Number.isSafeInteger(minor)) throw new HttpsError('out-of-range', 'Amount exceeds the supported precision.');
    return minor / scale;
  }
  const lines = review.items.map(it => {
    const item = resolveRate(card, overrides, it);
    if (!item || item.unit !== it.unit) {
      throw new HttpsError('failed-precondition', `Choose a rate for ${it.label} in ${it.unit}.`);
    }
    const unitRate = round(item.unitRate * card.severityFactor[it.severity]);
    const severity = it.severity[0].toUpperCase() + it.severity.slice(1);
    const what = it.label === item.label ? item.label : `${it.label} · ${item.label}`;
    return {label: `${what} · ${it.component} (${severity})`, quantity: it.quantity, unit: it.unit, unitRate, amount: it.quantity * unitRate};
  });
  const subtotal = round(lines.reduce((a, l) => a + l.amount, 0));
  const {mobilization, overheadPct, taxPct, taxLabel} = card.fees;
  const fees = {Mobilization: mobilization};
  for (const [key, name] of Object.entries(extras)) {
    const pct = additionalCosts[key];
    if (pct > 0) fees[`${name} ${pct}%`] = round(subtotal * pct / 100);
  }
  const base = subtotal + Object.values(fees).reduce((a, b) => a + b, 0);
  const overhead = round(base * overheadPct);
  fees[`Overhead ${Math.round(overheadPct * 100)}%`] = overhead;
  const tax = round((base + overhead) * taxPct);
  if (taxPct > 0) {
    const key = `${taxLabel} ${Math.round(taxPct * 100)}%`;
    if (key in fees) throw new HttpsError('failed-precondition', 'The tax label duplicates another fee.');
    fees[key] = tax;
  }
  return {rateVersion: version, currency, lines, fees, subtotal, total: round(base + overhead + tax)};
}
module.exports = {estimateCost, resolveRate};
