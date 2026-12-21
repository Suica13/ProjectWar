import {readUnit} from './unit-resources.mjs';
import fs from 'node:fs';
import {unitData} from 'file:///F:/ProjectWar/public/catalog.js';
const original=JSON.parse(fs.readFileSync('F:/ProjectWar/public/assets/rgm79.json'));
let mismatches=[];let checked=0;
for(const id of ['RGM_79','RGM_79_G','MS_06F','MS_09']) {
 const imported=readUnit(`data/units/${id}.json`);
 for(const variant of imported.variants) {
  const source=unitData(original,{unitId:id,kit:variant.id});
  const expectedHp=source.unit.stats.hp+9000; // These four legacy units received the one-time adjustment.
  if(expectedHp!==variant.unit.stats.hp)mismatches.push({id,kit:variant.id,field:'hp',source:expectedHp,actual:variant.unit.stats.hp});
  for(const weapon of source.weapons.filter(w=>w.type==='melee')) {
   const current=variant.weapons.find(w=>w.id===weapon.id);
   if(!current)continue;
   checked++;
   if(JSON.stringify(current.damageComponents)!==JSON.stringify(weapon.damageComponents))mismatches.push({id,weapon:weapon.id,field:'damageComponents',source:weapon.damageComponents,actual:current.damageComponents});
  }
 }
}
fs.writeFileSync('artifacts/verification/melee-reference-audit.json',JSON.stringify({checked,mismatches},null,2));console.log({checked,mismatches});process.exitCode=mismatches.length?1:0;
