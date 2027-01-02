import assert from 'node:assert/strict';
import fs from 'node:fs';
import {importedCombatStats} from '../tools/unit-combat-stats.mjs';
import {tuneChassis} from '../tools/t2-unit-profiles.mjs';

const gm = {attackBonuses:{shooting:20, shell:0, beam:0},
  defenses:{shell:{percent:10,flat:37.5},beam:{percent:5,flat:0},dp:{percent:10,flat:7.5}}};
const result = importedCombatStats(gm, {rawMod:true});
assert.deepEqual(result.attackBonuses,{shooting:20, shell:10, beam:10});
assert.deepEqual(result.defenses.shell,{percent:15,flat:37.5});
assert.deepEqual(result.defenses.dp,{percent:15,flat:7.5});
assert.equal(result.defenses.beam.percent,12.5);
assert.equal(result.defenses.sp.percent,10);
assert.equal(result.defenses.melee.percent,10);
assert.equal(gm.defenses.shell.percent,10);
assert.equal(gm.attackBonuses.shell,0);
assert.deepEqual(importedCombatStats(gm,{rawMod:true}),result);
assert.equal(importedCombatStats({defenses:{shell:{percent:5}}}).defenses.shell.percent,15);
assert.equal(importedCombatStats({attackBonuses:{beam:8}}).attackBonuses.beam,18);

// Imported chassis use the final capacity, including T2 overrides to a copied duel block.
function checkRecovery(unit) {
  assert.ok(Math.abs(unit.duel.boostRecoverSpeed * 7.5 - unit.boostCapacity) < 1e-6);
  assert.ok(Math.abs(unit.duel.boostOverHeatRecoverSpeed * 5 - unit.boostCapacity) < 1e-6);
}
for (const capacity of [0, 125, 165]) {
  const source = {boostCapacity:capacity,duel:{boostRecoverSpeed:25,boostOverHeatRecoverSpeed:35,dpMax:1000}};
  const converted = {...source, ...importedCombatStats(source)};
  checkRecovery(converted);
  assert.equal(converted.duel.dpMax,1000);
  assert.equal(source.duel.boostRecoverSpeed,25);
}
for (const [id, kind] of [['MS_06F2_EFSF','mech'],['RX_78GP03D','aircraft']]) {
  const chassis = {id,mobility:{},defenses:{},duel:{boostRecoverSpeed:25},stats:{},layers:[]};
  tuneChassis(chassis, new Set(), kind);
  checkRecovery(chassis);
}

const read = f => JSON.parse(fs.readFileSync(new URL('../data/'+f+'.json',import.meta.url)));
for (const path of ['gm','units/RGM_79','authored/units/RGM_79']) {
  const data = read(path);
  const unit = data.unit ?? data.variants[0].unit;
  checkRecovery(unit);
  for (const key of ['shell','beam','dp','sp']) assert.equal(unit.defenses[key].percent,result.defenses[key].percent,path);
  for (const key of ['shell','beam']) assert.equal(unit.attackBonuses[key],10,path);
}
console.log('PASS: fixed port stats, already-halved legacy data, GM definitions');
