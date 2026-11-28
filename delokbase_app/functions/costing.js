const {HttpsError} = require('firebase-functions/v2/https');
const {rateCard, extras} = require('./schema');

function estimateCost(data, version, currency, review, additionalCosts) {
  const parsed = rateCard.safeParse(data);
  if (!parsed.success || parsed.data.version !== version || parsed.data.currency !== currency) {
    throw new HttpsError('failed-precondition', 'The selected rate card is invalid.');
  }
  const card = parsed.data;
  const {quantity, unit} = review.measurement;
  const item = card.items[review.damageType];
  if (!item || item.unit !== unit) {
    throw new HttpsError('failed-precondition', 'Choose a rate that matches the damage type and measurement unit.');
  }
  const scale = 10 ** card.minorUnits;
  function round(value) {
    const minor = Math.round(value * scale);
    if (!Number.isSafeInteger(minor)) throw new HttpsError('out-of-range', 'Amount exceeds the supported precision.');
    return minor / scale;
  }
  const unitRate = round(item.unitRate * card.severityFactor[review.severity]);
  const subtotal = round(quantity * unitRate);
  const label = review.severity[0].toUpperCase() + review.severity.slice(1);
  const lines = [{label: `${item.label} · ${review.component} (${label})`, quantity, unit, unitRate, amount: quantity * unitRate}];
  const {mobilization, overheadPct, taxPct, taxLabel} = card.fees;
  const fees = {Mobilization: mobilization};
  for (const [key, name] of Object.entries(extras)) {
    const pct = additionalCosts[key];
    if (pct > 0) fees[`${name} ${pct}%`] = round(subtotal * pct / 100);
  }
  const base = subtotal + Object.values(fees).reduce((a,b) => a+b, 0);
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
module.exports = {estimateCost};
