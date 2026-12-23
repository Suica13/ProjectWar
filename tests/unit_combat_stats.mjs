import assert from 'node:assert/strict';
import fs from 'node:fs';
import {importedCombatStats} from '../tools/unit-combat-stats.mjs';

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

const read = f => JSON.parse(fs.readFileSync(new URL('../data/'+f+'.json',import.meta.url)));
for (const path of ['gm','units/RGM_79','authored/units/RGM_79']) {
  const data = read(path);
  const unit = data.unit ?? data.variants[0].unit;
  for (const key of ['shell','beam','dp','sp']) assert.equal(unit.defenses[key].percent,result.defenses[key].percent,path);
  for (const key of ['shell','beam']) assert.equal(unit.attackBonuses[key],10,path);
}
console.log('PASS: fixed port stats, already-halved legacy data, GM definitions');
