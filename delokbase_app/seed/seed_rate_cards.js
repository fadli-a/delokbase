// Publishes real unit-price schedules supplied by the project owner. Each
// JSON file must match the rateCard schema and identify its source.
const fs = require('node:fs');
const path = require('node:path');
const {rateCard} = require('../functions/schema');

async function main() {
  const dir = process.argv[2];
  const flags = process.argv.slice(3);
  if (!dir || dir.startsWith('-') || flags.some(flag => flag !== '--dry-run')) {
    throw new Error('Usage: node seed/seed_rate_cards.js <quote-directory> [--dry-run]');
  }
  const dryRun = flags.includes('--dry-run');
  const projectId = process.env.GCLOUD_PROJECT;
  if (!dryRun && !projectId) throw new Error('Set GCLOUD_PROJECT to the target Firebase project.');

  const files = fs.readdirSync(dir, {withFileTypes:true})
    .filter(file => file.isFile() && file.name.endsWith('.json'))
    .map(file => file.name).sort();
  if (files.length < 1 || files.length > 500) throw new Error('Provide 1–500 JSON rate cards.');
  const cards = new Map();
  for (const file of files) {
    const raw = JSON.parse(fs.readFileSync(path.join(dir, file), 'utf8'));
    const parsed = rateCard.safeParse(raw);
    if (!parsed.success) {
      const issue = parsed.error.issues[0];
      throw new Error(`${file}: ${issue.path.join('.')}: ${issue.message}`);
    }
    const source = typeof raw.source === 'string' ? raw.source.trim() : '';
    if (!source || source.length > 500) throw new Error(`${file}: identify the actual price source in 1–500 characters.`);
    if (parsed.data.version.startsWith('personal-')) throw new Error(`${file}: personal- is a reserved version prefix.`);
    if (!Object.keys(parsed.data.items).length) throw new Error(`${file}: provide at least one repair rate.`);
    const id = `${parsed.data.version}:${parsed.data.currency}`;
    if (cards.has(id)) throw new Error(`${file}: duplicate rate card ${id}.`);
    cards.set(id, {...parsed.data, source, active:true});
  }
  console.log(`${cards.size} rate card(s) validated.`);
  if (dryRun) return;
  const req = name => require(require.resolve(name, {paths:[path.join(__dirname,'..','functions')]}));
  const {initializeApp, applicationDefault} = req('firebase-admin/app');
  const {getFirestore} = req('firebase-admin/firestore');
  initializeApp({credential:applicationDefault(), projectId});
  const db = getFirestore();
  const batch = db.batch();
  for (const [id, data] of cards) batch.create(db.collection('rateCards').doc(id), data);
  await batch.commit();
  console.log(`Published ${cards.size} rate card(s) to ${projectId}.`);
}

main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
