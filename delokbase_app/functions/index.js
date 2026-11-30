const {createHash, randomUUID} = require('node:crypto');
const {isDeepStrictEqual} = require('node:util');
const {initializeApp} = require('firebase-admin/app');
const {getFirestore, Timestamp} = require('firebase-admin/firestore');
const {HttpsError, onCall} = require('firebase-functions/v2/https');
const {onObjectFinalized} = require('firebase-functions/v2/storage');
const {onDocumentUpdated} = require('firebase-functions/v2/firestore');
const {getMessaging} = require('firebase-admin/messaging');
const {defineString} = require('firebase-functions/params');
const schema = require('./schema');
const {estimateCost} = require('./costing');

initializeApp();
const db = getFirestore();
const region = defineString('DELOK_FUNCTIONS_REGION', {default: 'asia-southeast2'});
const storageRegion = defineString('DELOK_STORAGE_REGION', {default: 'asia-southeast2'});
const dayMs = 24 * 60 * 60_000;
const dailyInspectionLimit = 3;
const totalInspectionLimit = 5;
const chatDailyLimit = 10;
const judgeEmails = new Set(['judge@delokbase.app']);
const isJudge = token => typeof token?.email === 'string' && judgeEmails.has(token.email.toLowerCase());
const leaseMs = 15 * 60_000;

function callable(input, handle) {
  // The emulator has no attestation provider. Deployed callables require App Check.
  const enforceAppCheck = process.env.FUNCTIONS_EMULATOR !== 'true';
  return onCall({region, enforceAppCheck}, async (request) => {
    if (!request.auth) throw new HttpsError('unauthenticated', 'Sign in to access inspections.');
    const parsed = input.safeParse(request.data);
    if (!parsed.success) {
      const issue = parsed.error.issues[0];
      throw new HttpsError('invalid-argument', `Invalid ${issue.path.join('.')}: ${issue.message}`);
    }
    return handle(request.auth.uid, parsed.data, request.auth.token);
  });
}

function owned(input, handle) {
  return callable(input, (uid, data) => db.runTransaction(async tx => {
    const ref = db.collection('inspections').doc(data.inspectionId);
    const inspection = (await tx.get(ref)).data();
    if (!inspection || inspection.ownerUid !== uid) throw new HttpsError('not-found', 'Inspection not found.');
    return handle(tx, ref, inspection, data);
  }));
}

exports.beginInspection = callable(schema.start, async (uid, {requestId, ...form}, token) => {
  const id = createHash('sha256').update(JSON.stringify([uid, requestId])).digest('hex');
  const ref = db.collection('inspections').doc(id);
  const quota = db.collection('inspectionQuotas').doc(uid);
  return db.runTransaction(async tx => {
    const existing = await tx.get(ref);
    if (existing.exists) return {inspectionId: id};
    const now = Date.now();
    const quotaSnap = await tx.get(quota);
    const total = Number(quotaSnap.get('total') || 0);
    const starts = (quotaSnap.get('starts') || []).filter(t => t > now - dayMs);
    const maxTotal = isJudge(token) ? 50 : totalInspectionLimit;
    const maxDaily = isJudge(token) ? 20 : dailyInspectionLimit;
    if (total >= maxTotal) {
      throw new HttpsError('resource-exhausted', `Project limit reached (max ${maxTotal} inspections per account).`, {
        reason: 'total_limit',
        limit: maxTotal,
      });
    }
    if (starts.length >= maxDaily) {
      throw new HttpsError('resource-exhausted', `Daily inspection limit reached (${maxDaily} per day).`, {
        reason: 'daily_limit',
        retryAfterMs: starts[0] + dayMs - now,
        limit: maxDaily,
      });
    }
    tx.set(quota, {starts: [...starts, now], total: total + 1}, {merge: true});
    tx.create(ref, {
      ...form, ownerUid: uid, status: 'awaiting_upload', createdAt: Timestamp.fromMillis(now),
      photoSlots: Array.from({length: form.photoCount}, (_, i) => String(i)),
      uploadedSlots: [],
    });
    return {inspectionId: id};
  });
});

exports.consumeChatQuota = callable(schema.chatQuota, async (uid, _data, token) => {
  const ref = db.collection('chatQuotas').doc(uid);
  return db.runTransaction(async tx => {
    const now = Date.now();
    const maxDaily = isJudge(token) ? 50 : chatDailyLimit;
    const snap = await tx.get(ref);
    const turns = (snap.get('turns') || []).filter(t => t > now - dayMs);
    if (turns.length >= maxDaily) {
      throw new HttpsError('resource-exhausted', `Daily cloud chat limit reached (${maxDaily} per day).`, {
        reason: 'chat_limit',
        retryAfterMs: turns[0] + dayMs - now,
        limit: maxDaily,
        remaining: 0,
      });
    }
    tx.set(ref, {turns: [...turns, now]});
    return {remaining: maxDaily - turns.length - 1, limit: maxDaily};
  });
});

// Storage delivers finalized events at least once and may reorder them.
exports.inspectionFileFinalized = onObjectFinalized({region: storageRegion, retry: true}, async event => {
  const path = event.data.name || '';
  const match = /^inspections\/([^/]+)\/([^/]+)\/(?:photos\/(\d+)|(report\.pdf))$/.exec(path);
  if (!match) return;
  const [, uid, id, slot, report] = match;
  const ref = db.collection('inspections').doc(id);
  await db.runTransaction(async tx => {
    const i = (await tx.get(ref)).data();
    if (!i || i.ownerUid !== uid) return;
    if (report) {
      if (i.status === 'report_pending' && event.data.contentType === 'application/pdf') {
        tx.update(ref, {status: 'reported', reportPath: path});
      }
      return;
    }
    if (i.status !== 'awaiting_upload' || !i.photoSlots.includes(slot) || i.uploadedSlots.includes(slot)) return;
    const uploadedSlots = [...i.uploadedSlots, slot];
    if (uploadedSlots.length < i.photoCount) {
      tx.update(ref, {uploadedSlots});
      return;
    }
    tx.create(db.collection('detectionJobs').doc(id), {state: 'queued'});
    tx.update(ref, {uploadedSlots, status: 'queued'});
  });
});

const jobFor = ref => db.collection('detectionJobs').doc(ref.id);
const leaseError = () => new HttpsError('failed-precondition', 'Another client holds the lease or it expired.', {reason: 'lease'});

exports.claimDetection = owned(schema.inspection, async (tx, ref, i) => {
  const job = jobFor(ref);
  const current = (await tx.get(job)).data();
  if (!current || !['queued','detecting'].includes(i.status)) throw leaseError();
  if (i.status === 'detecting' && current.expiresAtMs > Date.now()) throw leaseError();
  const lease = {leaseId: randomUUID(), expiresAtMs: Date.now() + leaseMs};
  tx.set(job, {state: 'detecting', ...lease});
  tx.update(ref, {status: 'detecting'});
  return lease;
});

exports.releaseDetection = owned(schema.lease, async (tx, ref, i, {leaseId}) => {
  const job = jobFor(ref);
  const current = (await tx.get(job)).data();
  if (i.status === 'detecting' && current?.leaseId === leaseId) {
    tx.set(job, {state: 'queued'});
    tx.update(ref, {status: 'queued'});
  }
  return {};
});

exports.completeDetection = owned(schema.finish, async (tx, ref, i, {leaseId, detection}) => {
  const job = jobFor(ref);
  const current = (await tx.get(job)).data();
  if (current?.state === 'done' && current.leaseId === leaseId) return {};
  if (i.status !== 'detecting' || current?.leaseId !== leaseId || current.expiresAtMs <= Date.now()) throw leaseError();
  if (detection.findings.some(f => f.photoIndex >= i.photoCount)) {
    throw new HttpsError('invalid-argument', 'Finding refers to a missing photo.');
  }
  tx.set(job, {state: 'done', leaseId});
  tx.update(ref, {status: 'review_ready', detection: {...detection, at: new Date().toISOString()}});
  return {};
});

// The inspector corrects the AI's findings during review: moves or redraws
// damage areas and removes false positives. The engine stays recorded; the
// edit is marked so the report can say the areas were reviewed.
exports.reviseFindings = owned(schema.revise, async (tx, ref, i, {findings}) => {
  if (i.status !== 'review_ready' || !i.detection) {
    throw new HttpsError('failed-precondition', 'Findings are only editable during review.');
  }
  if (findings.some(f => f.photoIndex >= i.photoCount)) {
    throw new HttpsError('invalid-argument', 'Finding refers to a missing photo.');
  }
  if (isDeepStrictEqual(findings, i.detection.findings)) return {};
  tx.update(ref, {'detection.findings': findings, 'detection.editedAt': new Date().toISOString()});
  return {};
});

exports.saveGuidance = owned(schema.guidance, async (tx, ref, i, {guidance}) => {
  if (isDeepStrictEqual(i.guidance, guidance)) return {};
  if (i.status !== 'review_ready') throw new HttpsError('failed-precondition', 'Guidance is only editable during review.');
  tx.update(ref, {guidance});
  return {};
});

exports.prepareReport = owned(schema.prepare, async (tx, ref, i, {review, rateVersion}) => {
  if (['report_pending','reported'].includes(i.status)) {
    if (isDeepStrictEqual(review, i.review) && (rateVersion || 'not-applicable') === i.estimate.rateVersion) {
      return {estimate: i.estimate};
    }
    throw new HttpsError('failed-precondition', 'The approved inspection has already been frozen.');
  }
  if (i.status !== 'review_ready') throw new HttpsError('failed-precondition', 'Review the detection before preparing a report.');
  let estimate;
  if (!review && !rateVersion && i.detection.findings.length === 0) {
    estimate = {rateVersion: 'not-applicable', currency: i.currency, lines: [], fees: {}, subtotal: 0, total: 0};
  } else {
    if (!review || !rateVersion || review.items.some(it => it.photoIndex >= i.photoCount)) {
      throw new HttpsError('invalid-argument', 'Approved damages with quantities and a matching rate card are required.');
    }
    const collection = rateVersion.startsWith('personal-')
      ? db.collection('users').doc(i.ownerUid).collection('rateCards')
      : db.collection('rateCards');
    const card = await tx.get(collection.doc(`${rateVersion}:${i.currency}`));
    if (!card.exists) throw new HttpsError('not-found', 'Rate card not found.');
    // The inspector's own unit rates in this currency override the card's.
    const overrides = (await tx.get(
      db.collection('users').doc(i.ownerUid).collection('rateOverrides').where('currency', '==', i.currency),
    )).docs.map(d => d.data());
    const publishedRate = card.data();
    if (publishedRate.active !== true || typeof publishedRate.source !== 'string' || !publishedRate.source.trim()) {
      throw new HttpsError('failed-precondition', 'Select a published quote with a source.');
    }
    estimate = estimateCost(publishedRate, rateVersion, i.currency, review, i.additionalCosts, overrides);
  }
  tx.update(ref, {review, estimate, status: 'report_pending'});
  return {estimate};
});

// After approval and before the PDF: the model's repair and prevention plan
// for the approved damages. It may be rewritten until the report is saved.
exports.savePlan = owned(schema.plan, async (tx, ref, i, {plan}) => {
  if (isDeepStrictEqual(i.plan, plan)) return {};
  if (i.status !== 'report_pending') throw new HttpsError('failed-precondition', 'Approve the damages before writing the plan.');
  const count = i.review?.items?.length ?? 0;
  if (plan.items.some(p => p.item >= count)) throw new HttpsError('invalid-argument', 'The plan refers to a damage that was not approved.');
  tx.update(ref, {plan});
  return {};
});

// Push to the owner's devices when an inspection reaches a state that needs
// them: findings ready for review, report saved, or a failure. Devices are
// registered by the app under users/{uid}/devices/{fcmToken}.
const pushCopy = {
  review_ready: i => {
    const n = (i.detection?.findings || []).length;
    return {
      title: 'Detection finished',
      body: `${i.objectName}: ${n === 0 ? 'no damage found' : `${n} finding${n === 1 ? '' : 's'} ready for review`}.`,
    };
  },
  reported: i => ({title: 'Report ready', body: `${i.objectName}: the PDF report is saved.`}),
  failed: i => ({title: 'Inspection needs attention', body: `${i.objectName}: ${i.error || 'processing failed'}.`}),
};

exports.notifyInspectionStatus = onDocumentUpdated({document: 'inspections/{id}', region}, async event => {
  const before = event.data?.before.data();
  const after = event.data?.after.data();
  if (!before || !after || before.status === after.status) return;
  const copy = pushCopy[after.status]?.(after);
  if (!copy) return;
  const devices = await db.collection('users').doc(after.ownerUid).collection('devices').get();
  if (devices.empty) return;
  const tokens = devices.docs.map(d => d.id);
  const id = event.params.id;
  const res = await getMessaging().sendEachForMulticast({
    tokens,
    notification: copy,
    data: {inspectionId: id, status: after.status},
    android: {priority: 'high', notification: {tag: id}},
    apns: {payload: {aps: {sound: 'default', 'thread-id': id}}},
    webpush: {fcmOptions: {link: '/'}, notification: {icon: '/icons/Icon-192.png', tag: id}},
  });
  // Drop tokens FCM says are gone (app uninstalled, signed out elsewhere).
  const stale = res.responses
    .map((r, i) => (!r.success && ['messaging/registration-token-not-registered', 'messaging/invalid-registration-token']
      .includes(r.error?.code) ? devices.docs[i].ref : null))
    .filter(Boolean);
  await Promise.all(stale.map(ref => ref.delete()));
});
