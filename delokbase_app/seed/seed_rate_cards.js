// Publishes the shared rate cards in seed/rate_cards/ to Firestore
// (rateCards/{version}:{currency}, active: true). Every card is validated
// with the same schema prepareReport uses before anything is written.
//
//   node seed/seed_rate_cards.js --dry-run     validate only
//   node seed/seed_rate_cards.js               write to Firestore
//
// Writing needs Google credentials with Firestore access to the project:
// set GOOGLE_APPLICATION_CREDENTIALS to a service account key file (Firebase
// Console → Project settings → Service accounts → Generate new private key),
// and keep that file out of git. Uses firebase-admin from ../functions.
const fs = require('node:fs');
const path = require('node:path');

const functionsDir = path.join(__dirname, '..', 'functions');
const req = name => require(require.resolve(name, {paths: [functionsDir]}));
const {rateCard} = require(path.join(functionsDir, 'schema.js'));

const projectId = process.env.GCLOUD_PROJECT || 'delokbase';
const dryRun = process.argv.includes('--dry-run');
const dir = path.join(__dirname, 'rate_cards');

const cards = fs.readdirSync(dir).filter(f => f.endsWith('.json')).sort().map(file => {
  const raw = JSON.parse(fs.readFileSync(path.join(dir, file), 'utf8'));
  const parsed = rateCard.safeParse(raw);
  if (!parsed.success) {
    const issue = parsed.error.issues[0];
    throw new Error(`${file}: ${issue.path.join('.')}: ${issue.message}`);
  }
  // Keep the note for people reading the catalog; the schema drops unknown keys.
  return {id: `${parsed.data.version}:${parsed.data.currency}`, data: {...parsed.data, note: raw.note || '', active: true}};
});

console.log(`${cards.length} rate cards valid: ${cards.map(c => c.id).join(', ')}`);
if (dryRun) process.exit(0);

(async () => {
  const {initializeApp, applicationDefault} = req('firebase-admin/app');
  const {getFirestore} = req('firebase-admin/firestore');
  initializeApp({credential: applicationDefault(), projectId});
  const db = getFirestore();
  const batch = db.batch();
  for (const c of cards) batch.set(db.collection('rateCards').doc(c.id), c.data);
  await batch.commit();
  console.log(`Wrote ${cards.length} documents to ${projectId}/rateCards.`);
})().catch(e => {
  console.error(e.message);
  process.exit(1);
});
