const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {readFileSync} = require('node:fs');
const {after, before, test} = require('node:test');
const {initializeTestEnvironment, assertSucceeds, assertFails} = require('@firebase/rules-unit-testing');
const {getDoc, setDoc, updateDoc, doc} = require('firebase/firestore');
const {getBytes, ref, uploadBytes} = require('firebase/storage');

const projectId = 'demo-delokbase';
if (process.env.GCLOUD_PROJECT !== projectId || !process.env.FIRESTORE_EMULATOR_HOST || !process.env.FIREBASE_STORAGE_EMULATOR_HOST) {
  throw new Error('Use npm run test:emulators to test against the isolated demo project.');
}
const svc = require('../index');
const {getFirestore} = require('firebase-admin/firestore');
const db = getFirestore();
let clients;
const call = (name, uid, data, email) =>
  svc[name].run({auth: uid ? {uid, token: email ? {email} : {}} : undefined, data});
const start = (owner, requestId, body = {}) => call('beginInspection', owner, {
  requestId, objectName: 'Inspection test fixture', currency: 'IDR', location: '', photoCount: 2, ...body,
});
const finalize = (name, contentType) => svc.inspectionFileFinalized.run({data: {name, contentType}});
const card = {
  version: 'personal-inspection-test', currency: 'IDR', minorUnits: 0,
  items: {crack: {label: 'Test quote', unit: 'm', unitRate: 100}},
  severityFactor: {minor: 1, moderate: 1.2, severe: 1.5, critical: 2},
  fees: {mobilization: 10, taxPct: 0.1, overheadPct: 0},
  source: 'Test fixture', active: true,
};
const review = {
  items: [{
    type: 'crack', label: 'Crack', component: 'Wall', material: 'masonry', severity: 'moderate',
    photoIndex: 0, quantity: 2, unit: 'm', method: 'field', outline: [], findingIndex: 0,
  }],
  scales: [], notes: '',
};
before(async () => {
  clients = await initializeTestEnvironment({
    projectId,
    firestore: {rules: readFileSync('../firestore.rules', 'utf8')},
    storage: {rules: readFileSync('../storage.rules', 'utf8')},
  });
});
after(async () => { await clients?.cleanup(); await db.terminate(); });

test('reservation deduplication, quota, and ownership', async () => {
  const user = randomUUID();
  const [a,b] = await Promise.all([start(user, 'same'), start(user, 'same')]);
  assert.deepEqual(a,b);
  await Promise.all(Array.from({length:2}, (_,i) => start(user, 'extra' + i)));
  await assert.rejects(
    start(user, 'overflow'),
    e => e.code === 'resource-exhausted' && e.details.reason === 'daily_limit' && e.details.retryAfterMs > 0,
  );
  const capped = randomUUID();
  await db.collection('inspectionQuotas').doc(capped).set({total: 5, starts: []});
  await assert.rejects(
    start(capped, 'over-total'),
    e => e.code === 'resource-exhausted' && e.details.reason === 'total_limit',
  );
  const judge = randomUUID();
  for (let i = 0; i < 4; i++) {
    await call('beginInspection', judge, {
      requestId: 'judge-' + i, objectName: 'Judge test', currency: 'IDR', location: '', photoCount: 1,
    }, 'judge@delokbase.app');
  }
  await assert.rejects(start(null, 'anon'), e => e.code === 'unauthenticated');
  await assert.rejects(call('claimDetection','other',a), e => e.code === 'not-found');
  await assertSucceeds(getDoc(doc(clients.authenticatedContext(user).firestore(), 'inspections', a.inspectionId)));
  await assertFails(getDoc(doc(clients.authenticatedContext('other').firestore(), 'inspections', a.inspectionId)));
  await assertFails(updateDoc(doc(clients.authenticatedContext(user).firestore(), 'inspections', a.inspectionId), {status:'reported'}));
});

test('cloud chat daily quota limits regular users', async () => {
  const user = randomUUID();
  for (let i = 0; i < 10; i++) {
    const res = await call('consumeChatQuota', user, {});
    assert.deepEqual(res, {remaining: 9 - i, limit: 10});
  }
  await assert.rejects(
    call('consumeChatQuota', user, {}),
    e => e.code === 'resource-exhausted' && e.details.reason === 'chat_limit' && e.details.retryAfterMs > 0,
  );
});

test('photo slots, detection lease, authoritative pricing, and a private immutable PDF', async () => {
  const user = randomUUID();
  const request = await start(user, 'report');
  const id = request.inspectionId;
  const client = clients.authenticatedContext(user);
  const other = clients.authenticatedContext('other');
  const userDb = client.firestore();
  const storage = client.storage();
  const path = 'inspections/' + user + '/' + id;
  const inspection = db.collection('inspections').doc(id);
  const payload = new Uint8Array([0xff,0xd8,0xff]);
  const upload = (s, object, kind) => uploadBytes(ref(s, path + '/' + object), payload, {contentType:kind});
  await assertFails(upload(other.storage(), 'photos/0','image/jpeg'));
  await assertFails(upload(storage, 'photos/2','image/jpeg'));
  await assertFails(upload(storage, 'photos/0','text/plain'));
  await assertFails(upload(storage, 'report.pdf','application/pdf'));
  for (const n of [1,0]) {
    await assertSucceeds(upload(storage, 'photos/'+n, 'image/jpeg'));
    await finalize(path+'/photos/'+n, 'image/jpeg');
    await finalize(path+'/photos/'+n, 'image/jpeg');
  }
  assert.equal((await inspection.get()).get('status'), 'queued');
  await assertFails(upload(storage, 'photos/0','image/jpeg'));
  const lease = await call('claimDetection',user,request);
  await assert.rejects(call('claimDetection',user,request), e => e.details.reason === 'lease');
  await call('releaseDetection',user,{...request,leaseId:lease.leaseId});
  const next = await call('claimDetection',user,request);
  const detection = {engine:'test',at:'2020-01-01',findings:[{
    type:'crack', severity:'moderate', description:'Test finding', confidence:0.8, component:'Wall', material:'masonry', photoIndex:0,
  }]};
  await assert.rejects(call('completeDetection',user,{...request,leaseId:lease.leaseId,detection}), e => e.code==='failed-precondition');
  await call('completeDetection',user,{...request,leaseId:next.leaseId,detection});
  await call('completeDetection',user,{...request,leaseId:next.leaseId,detection});
  const pricing = {...request,review,rateVersion:card.version};
  await assert.rejects(call('prepareReport',user,{...request,review:null,rateVersion:null}), e=>e.code==='invalid-argument');
  await assert.rejects(call('prepareReport',user,pricing), e=>e.code==='not-found');
  await db.doc('rateCards/legacy-sample:IDR').set({...card, version:'legacy-sample', source:null});
  await assert.rejects(
    call('prepareReport', user, {...pricing, rateVersion:'legacy-sample'}),
    e => e.code === 'failed-precondition' && e.message === 'Select a published quote with a source.',
  );
  const catalog = 'users/'+user+'/rateCards/'+card.version+':IDR';
  await assertFails(setDoc(doc(other.firestore(), catalog),card));
  await assertSucceeds(setDoc(doc(userDb,catalog),card));
  await assertFails(updateDoc(doc(userDb,catalog),{version:'tampered'}));
  const estimate = await call('prepareReport',user,pricing);
  assert.equal(estimate.estimate.total,275);
  assert.deepEqual(await call('prepareReport',user,pricing),estimate);
  await assert.rejects(call('prepareReport',user,{...pricing,review:{...review,notes:'changed'}}));
  await assertSucceeds(upload(storage, 'report.pdf', 'application/pdf'));
  await finalize(path+'/report.pdf','application/pdf');
  assert.equal((await inspection.get()).get('status'),'reported');
  await assertFails(upload(storage, 'report.pdf', 'application/pdf'));
  await assertSucceeds(getBytes(ref(storage, path+'/report.pdf')));
  await assertFails(getBytes(ref(other.storage(), path+'/report.pdf')));
});
