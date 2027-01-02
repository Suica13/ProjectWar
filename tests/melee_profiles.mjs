// Run with node tests/melee_profiles.mjs. Verify serialized kit overrides as well
// as the shared weapon library; "combos" arrays replace the entire base array.
import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {tuneMeleeDamage} from '../tools/t2-weapon-profiles.mjs';
import {resolveResources} from '../tools/unit-resources.mjs';

const root = path.resolve(import.meta.dirname, '../data');
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const sum = parts => Object.values(parts).reduce((total, n) => total + n, 0);
const library = new Map();
let overrides = 0;

function hits(w) {
  return (w.combos ?? []).map(s => [sum(s.damageComponents ?? w.damageComponents), s.dpDamage, s.strikes]);
}

function check(w, context) {
  const profile = w.damageProfile;
  assert.equal(sum(w.damageComponents), w.damage, context);
  assert.equal(w.damagePerShot, w.damage, context);
  assert.deepEqual(profile.direct, {components:w.damageComponents, dp:w.nativePayload.DpDamage}, context);
  if (w.combos?.length) {
    assert.equal(w.boostLungeHeat, 25, context);
    assert.equal(w.boostLungeSpeedPercent, w.meleeCharge ? 112.5 : 75, context);
  }
  if (w.meleeCharge) {
    const spec = w.meleeCharge;
    assert.deepEqual(hits(w), [[30000,1250,1]], context);
    assert.equal(w.damage * spec.baseDamageMultiplier * spec.damageMultiplier, 60000, context);
    assert.equal(profile.direct.dp * spec.baseDpMultiplier, 1250, context);
    assert.equal(profile.direct.dp * spec.fullDpMultiplier, 1750, context);
    assert.deepEqual([sum(profile.charged.components),profile.charged.dp], [60000,1750], context);
  }
  const rebuilt = structuredClone(w);
  tuneMeleeDamage(rebuilt);
  assert.deepEqual(rebuilt.damageProfile, profile, context);
  assert.deepEqual(rebuilt.combos,w.combos,context);
  assert.deepEqual(rebuilt.clashFinish,w.clashFinish,context);
  assert.deepEqual(rebuilt.counter,w.counter,context);
}

const folder = path.join(root,'library/weapons');
for (const name of fs.readdirSync(folder)) {
  const file = path.join(folder,name,'weapon.json');
  if (!fs.existsSync(file)) continue;
  const w = read(file);
  if (w.type !== 'melee') continue;
  library.set(w.id, w);
  check(w,w.id);
}
for (const [id,expected] of Object.entries({
  EF_BeamSaber_Dash_Sweep:[[20000,1000,1]],
  ZN_HeatHawk_Dash_Sweep:[[20000,1000,1]],
  GBO2_Common_Kick_A:[[15000,1000,1]],
  GBO2_Common_Kick_A_L:[[15000,1000,1]],
  EF_BeamSaber_AF_A:[[20000,1000,1],[20000,1000,1]],
  EF_BeamSaber_Double_AALDF:[[20000,1000,1],[20000,1000,1],[15000,750,2]],
  EF_BeamSaber_Double_DHDHLDB_Blue:[[20000,1000,1],[20000,1000,1],[15000,750,2]],
  ZN_HeatSword_Double_DE:[[15000,750,1]],
  EF_BeamSaber_Double_DE:[[15000,750,1]], // separate per-blade hit sets over one revolution
  EF_BeamDagger_Double_DG:[[15000,750,1]],
  EF_BeamDagger_Double_AALDE:[[20000,1000,1],[20000,1000,1],[15000,750,1]],
  ZN_HeatHawk_ACT_Double:[[20000,1000,1],[20000,1000,1],[15000,750,2]],
  Common_Cqb_A:[[15000,1000,1]],
  Common_Cqb_Double_A:[[10000,750,2]],
  Common_Cqb_BBB_EMS_05M:[[15000,1000,3]],
  Common_ShieldAttack_AL:[[20000,1000,3]],
  EF_BeamJavelin_BF_B:[[30000,1250,1],[30000,1250,1]],
  ZN_TwinBeamSword_AF:[[30000,1250,1],[30000,1250,1]],
  ZN_MS_15B_BeamLance_B2:[[30000,1250,2]],
  ZN_YMS_15_BeamSaber_B3:[[20000,1000,3]],
})) assert.deepEqual(hits(library.get(id)),expected,id);

function visit(value, file) {
  if (!value || typeof value !== 'object') return;
  const id = value.$resource?.match(/^res:\/\/data\/library\/weapons\/([^/]+)\/weapon\.json$/)?.[1];
  if (library.has(id) && value.overrides) {
    check(resolveResources(value), file+' '+id);
    overrides++;
  }
  for (const child of Object.values(value)) visit(child, file);
}
for (const dir of ['units','authored/units','library/abilities']) {
  for (const name of fs.readdirSync(path.join(root,dir))) {
    if (name.endsWith('.json')) visit(read(path.join(root,dir,name)),name);
  }
}
check(read(path.join(root,'gm.json')).weapons.find(w => w.type === 'melee'),'gm.json');
assert(overrides > 0);
console.log('Melee library',library.size,'weapons,',overrides,'kit overrides and GM sample checked');
