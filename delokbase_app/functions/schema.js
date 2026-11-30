const {z} = require('zod');

const damageTypes = ['crack', 'spalling', 'exposed_rebar', 'corrosion', 'coating_failure', 'delamination', 'wear', 'moisture', 'decay', 'deformation', 'breakage', 'other'];
const materials = ['concrete', 'steel', 'masonry', 'timber', 'asphalt', 'coating', 'polymer', 'glass', 'composite', 'other'];
const severities = ['minor', 'moderate', 'severe', 'critical'];
const extras = {
  misc_engineering: 'Miscellaneous engineering',
  safety_health: 'Labor safety & health equipment',
  air_pollution: 'Air pollution prevention',
  project_management: 'Project management',
  temporary_electricity: 'Temporary electricity',
};
const unit = z.enum(['m', 'm2', 'unit']);
const probability = z.number().min(0).max(1);
const photoIndex = z.int().min(0).max(9);
const text = (max) => z.string().trim().min(1).max(max);
const id = z.string().regex(/^[a-zA-Z0-9_-]{1,128}$/);
const currency = z.string().regex(/^[A-Z]{3}$/);
const version = z.string().regex(/^[a-zA-Z0-9_.-]{1,96}$/);
const inspection = z.object({inspectionId: id});
const lease = inspection.extend({leaseId: id});
const start = z.object({
  requestId: id,
  objectName: text(300),
  location: z.string().trim().max(500),
  photoCount: z.int().min(1).max(5),
  currency,
  inspectorName: z.string().trim().max(300).default(''),
  weather: z.enum(['sunny', 'partly_cloudy', 'cloudy', 'rainy', 'thunderstorm', 'windy', 'foggy']).nullish(),
  inspectedAt: z.iso.datetime({offset:true}).nullish(),
  additionalCosts: z.partialRecord(z.enum(Object.keys(extras)), z.number().min(0).max(20)).default({}),
});
const point = z.object({x: probability, y: probability});
// Normalized (0..1) location of a finding on its photo, for the overlay.
const box = z.object({left: probability, top: probability, right: probability, bottom: probability})
  .refine(b => b.right > b.left && b.bottom > b.top, 'Box must have a positive size.');
const finding = z.object({
  type: z.enum(damageTypes), severity: z.enum(severities), description: text(1800),
  confidence: probability, component: z.string().max(300).nullable(), material: z.enum(materials).nullable(), photoIndex,
  box: box.nullish(), outline: z.array(point).max(160).default([]),
  outlineSource: z.enum(['detected', 'traced', 'mask', 'refined', 'snapped', 'edited']).nullish(),
  label: z.string().trim().max(120).nullish(),
});
const finish = lease.extend({detection: z.object({
  findings: z.array(finding).max(100), engine: text(200), at: z.string().max(64),
})});
// The inspector's corrections to the detected findings (areas, deletions).
const revise = inspection.extend({findings: z.array(finding).max(100)});
const guidance = inspection.extend({guidance: z.object({
  text: text(32000), engine: text(200),
  sources: z.array(z.object({id: text(200), source: text(2048), title: text(500), text: text(12000).optional()})).max(10),
})});
const measurement = z.object({
  method: z.enum(['photo', 'field']), photoIndex, quantity: z.number().positive().max(1e9), unit,
  outline: z.array(point).max(1500), reference: z.tuple([point, point]).nullish(),
  referenceLengthM: z.number().positive().max(1e7).nullish(),
});
const approvedItem = z.object({
  type: z.enum(damageTypes), label: text(120), component: text(300), material: z.enum(materials),
  severity: z.enum(severities), photoIndex, quantity: z.number().positive().max(1e9), unit,
  method: z.enum(['photo', 'field']), outline: z.array(point).max(160).default([]),
  findingIndex: z.int().min(0).max(99).nullish(),
});
const photoScale = z.object({photoIndex, reference: z.tuple([point, point]), lengthM: z.number().positive().max(1e7)});
const prepare = inspection.extend({rateVersion: version.nullable(), review: z.object({
  items: z.array(approvedItem).min(1).max(100),
  scales: z.array(photoScale).max(10).default([]),
  notes: z.string().max(8000).default(''),
}).nullable()});
// The model's repair and prevention plan for the approved damages.
const plan = inspection.extend({plan: z.object({
  summary: z.string().trim().max(4000),
  engine: text(200),
  at: z.string().max(64),
  items: z.array(z.object({
    item: z.int().min(0).max(99),
    priority: z.enum(['immediate', 'soon', 'planned', 'monitor']),
    repair: z.array(text(600)).min(1).max(10),
    prevention: z.array(text(600)).max(10),
    sources: z.array(text(400)).max(10).default([]),
  })).max(100),
})});
// The inspector's own unit rate (users/{uid}/rateOverrides).
const rateOverride = z.object({
  currency, category: z.enum(damageTypes), element: text(120), name: text(120), unit,
  unitRate: z.number().min(0).max(1e12), label: text(300), source: text(500),
});
const rateCard = z.object({
  version, currency, minorUnits: z.int().min(0).max(4).default(0),
  items: z.partialRecord(z.enum(damageTypes), z.object({label: text(300), unit, unitRate: z.number().min(0).max(1e12)})),
  severityFactor: z.record(z.enum(severities), z.number().positive().max(100)),
  fees: z.object({mobilization: z.number().min(0).max(1e12), taxPct: probability, overheadPct: probability, taxLabel: text(100).default('VAT')}),
});
const chatQuota = z.object({inspectionId: id.optional()}).default({});
module.exports = {inspection, lease, start, finish, revise, guidance, prepare, plan, rateCard, rateOverride, chatQuota, extras};
