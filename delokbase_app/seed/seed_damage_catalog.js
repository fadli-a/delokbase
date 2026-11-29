// Publishes the default damage catalog (common damage per element) in
// seed/damage_catalog.json to Firestore: damageCatalog/{element-name}.
// Inspectors add their own names in the app (users/{uid}/damageCatalog).
//
//   node seed/seed_damage_catalog.js --dry-run     validate only
//   node seed/seed_damage_catalog.js               write (set GCLOUD_PROJECT
//                                                  and Application Default Credentials)
const fs = require('node:fs');
const path = require('node:path');

const damageTypes = ['crack', 'spalling', 'exposed_rebar', 'corrosion', 'coating_failure', 'delamination', 'wear', 'moisture', 'decay', 'deformation', 'breakage', 'other'];

async function main() {
  const dryRun = process.argv.includes('--dry-run');
  const projectId = process.env.GCLOUD_PROJECT;
  if (!dryRun && !projectId) throw new Error('Set GCLOUD_PROJECT to the target Firebase project.');
  const entries = JSON.parse(fs.readFileSync(path.join(__dirname, 'damage_catalog.json'), 'utf8'));
  const docs = new Map();
  for (const e of entries) {
    if (typeof e.element !== 'string' || !e.element.trim() || typeof e.name !== 'string' || !e.name.trim() || e.name.length > 120) {
      throw new Error(`Invalid entry: ${JSON.stringify(e)}`);
    }
    if (!damageTypes.includes(e.category)) throw new Error(`Unknown category ${e.category} for ${e.name}.`);
    const id = `${e.element}-${e.name}`.toLowerCase().replace(/[^a-z0-9]+/g, '-').replace(/^-|-$/g, '');
    if (docs.has(id)) throw new Error(`Duplicate entry ${id}.`);
    docs.set(id, {element: e.element, name: e.name, category: e.category, order: e.order ?? 0});
  }
  console.log(`${docs.size} damage catalog entries validated.`);
  if (dryRun) return;
  const req = name => require(require.resolve(name, {paths: [path.join(__dirname, '..', 'functions')]}));
  const {initializeApp, applicationDefault} = req('firebase-admin/app');
  const {getFirestore} = req('firebase-admin/firestore');
  initializeApp({credential: applicationDefault(), projectId});
  const db = getFirestore();
  const batch = db.batch();
  for (const [id, data] of docs) batch.set(db.collection('damageCatalog').doc(id), data);
  await batch.commit();
  console.log(`Published ${docs.size} entries to ${projectId}/damageCatalog.`);
}

main().catch(error => {
  console.error(error.message);
  process.exitCode = 1;
});
