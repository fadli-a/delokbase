const assert = require('node:assert/strict');
const {randomUUID} = require('node:crypto');
const {setTimeout: delay} = require('node:timers/promises');
const {test} = require('node:test');
const {initializeApp, deleteApp} = require('firebase/app');
const {getAuth, connectAuthEmulator, signInAnonymously} = require('firebase/auth');
const {getFunctions, connectFunctionsEmulator, httpsCallable} = require('firebase/functions');
const {getFirestore, connectFirestoreEmulator, doc, getDocFromServer, terminate} = require('firebase/firestore');
const {getStorage, connectStorageEmulator, ref, uploadBytes, getBytes} = require('firebase/storage');

const projectId = 'demo-delokbase';
if (process.env.GCLOUD_PROJECT !== projectId || !process.env.FIREBASE_AUTH_EMULATOR_HOST) {
  throw new Error('Run this test with the Firebase Emulator Suite using npm test.');
}

function hostAndPort(value, service) {
  if (!value) throw new Error(`${service} emulator must be running.`);
  const url = new URL('http://' + value);
  return [url.hostname, Number(url.port)];
}

test('Firebase client can reserve, upload, process, and retrieve a private report', {timeout: 60_000}, async () => {
  const app = initializeApp({projectId, apiKey:'local-emulator', storageBucket:projectId+'.appspot.com'});
  const auth = getAuth(app);
  const firestore = getFirestore(app);
  const storage = getStorage(app);
  const functions = getFunctions(app, 'asia-southeast2');
  try {
    connectAuthEmulator(auth, 'http://' + process.env.FIREBASE_AUTH_EMULATOR_HOST);
    connectFirestoreEmulator(firestore, ...hostAndPort(process.env.FIRESTORE_EMULATOR_HOST, 'Firestore'));
    connectStorageEmulator(storage, ...hostAndPort(process.env.FIREBASE_STORAGE_EMULATOR_HOST, 'Storage'));
    connectFunctionsEmulator(functions, '127.0.0.1', 5001);
    const call = async (name, data) => (await httpsCallable(functions, name)(data)).data;
    const reservation = {requestId:randomUUID(), objectName:'Emulator test', location:'', photoCount:1, currency:'IDR'};
    await assert.rejects(call('beginInspection', reservation), err => err.code === 'functions/unauthenticated');
    const {user} = await signInAnonymously(auth);
    const {inspectionId} = await call('beginInspection', reservation);
    const inspection = doc(firestore, 'inspections', inspectionId);
    const prefix = `inspections/${user.uid}/${inspectionId}`;

    async function waitForStatus(expected) {
      const deadline = Date.now() + 20_000;
      let status;
      do {
        status = (await getDocFromServer(inspection)).get('status');
        if (status === expected) return;
        await delay(250);
      } while (Date.now() < deadline);
      assert.equal(status, expected);
    }

    const photo = Buffer.from('iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mP8/x8AAwMCAO+/aZkAAAAASUVORK5CYII=', 'base64');
    await uploadBytes(ref(storage, prefix+'/photos/0'), photo, {contentType:'image/png'});
    await waitForStatus('queued');

    const {leaseId} = await call('claimDetection', {inspectionId});
    await call('completeDetection', {
      inspectionId, leaseId,
      detection:{engine:'integration-test', at:new Date().toISOString(), findings:[]},
    });
    const {estimate} = await call('prepareReport', {inspectionId, review:null, rateVersion:null});
    assert.equal(estimate.total,0);
    const report = ref(storage, prefix+'/report.pdf');
    const bytes = Buffer.from('%PDF-1.7\n%%EOF\n');
    await uploadBytes(report, bytes, {contentType:'application/pdf'});
    await waitForStatus('reported');
    assert.deepEqual(Buffer.from(await getBytes(report)),bytes);
  } finally {
    await terminate(firestore);
    await deleteApp(app);
  }
});
