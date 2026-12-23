import {importedCombatStats} from './unit-combat-stats.mjs';
import {catalogHp} from './unit-durability.mjs';
import {alignMobility} from './mobility-units.mjs';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {unitData,mainSlots} from 'file:///F:/ProjectWar/public/catalog.js';
import {unitRadarRatings} from 'file:///F:/ProjectWar/public/unit-radar.js';
import {bindingLabel} from 'file:///F:/ProjectWar/public/equipment-bindings.js';
import {tagLabel} from 'file:///F:/ProjectWar/public/player-labels.js';
const root=path.resolve(import.meta.dirname,'..'),source='F:/ProjectWar/public/assets';
const raw=JSON.parse(fs.readFileSync(path.join(source,'rgm79.json')));
const catalog=JSON.parse(fs.readFileSync(path.join(root,'data/catalog.json')));
const manifest=JSON.parse(fs.readFileSync(path.join(root,'data/import-manifest.json')));
const files=new Map(manifest.files.map(f=>[f.file,f]));
const avatar='pilots/Pilot_EFSF_0079_Common_1.png';
const avatarBytes=fs.readFileSync(path.join(source,avatar));
fs.mkdirSync(path.join(root,'assets/pilots'),{recursive:true});fs.writeFileSync(path.join(root,'assets',avatar),avatarBytes);
files.set(avatar,{file:avatar,sha256:crypto.createHash('sha256').update(avatarBytes).digest('hex')});
const art={};
for(const [id,facility] of Object.entries(raw.facilities)){
 art[id]={name:facility.name,layers:facility.layers.map((layer,i)=>{
  const file=`ui/facilities/${id}-${i}.png`,bytes=Buffer.from(layer.src.split(',')[1],'base64');
  const dest=path.join(root,'assets',file);fs.mkdirSync(path.dirname(dest),{recursive:true});fs.writeFileSync(dest,bytes);
  files.set(file,{file,sha256:crypto.createHash('sha256').update(bytes).digest('hex')});
  return {...layer,src:'res://assets/'+file};
 })};
}
function compact(u){u=alignMobility(structuredClone(u));const keys=['stats','shield','mobility','sourceStats','attackBonuses','defenses','boostCapacity','duel','equipmentBoostSpeedPenalty','equipmentTurnSpeedPenalty'];return Object.fromEntries(keys.filter(k=>u[k]!==undefined).map(k=>[k,u[k]]));}
const hp = new Map(catalog.units.map(({id}) =>
 [id, catalogHp(path.join(root,'data/units',id+'.json'),unitData(raw,id).unit)]));
function balancedUnit(id, kit) {
 const unit=unitData(raw,kit ? {unitId:id,kit} : id).unit;
 return {...unit,...importedCombatStats(unit),stats:{...unit.stats,hp:hp.get(id)}};
}
const reference=balancedUnit('RX_78_2');
const units={};for(const entry of catalog.units){const m=unitData(raw,entry.id);units[entry.id]={labels:[...m.unit.tags,...m.unit.unitTags||[]].map(tagLabel),adaptability:m.unit.stats.adaptability||{},role:m.unit.combatRole||'',parts:m.unit.parts||[],radar:unitRadarRatings(balancedUnit(entry.id,entry.kits[0].id),reference),equipment:mainSlots(unitData(raw,{unitId:entry.id,kit:entry.kits[0].id}),entry.kits[0].id).map(i=>unitData(raw,{unitId:entry.id,kit:entry.kits[0].id}).weapons[i].name).join(' / '),bindings:Object.fromEntries(Object.entries(m.loadoutLibrary||{}).map(([key,v])=>[v.weapon.id,bindingLabel(m,key)]))};}
fs.writeFileSync(path.join(root,'data/menu_reference.json'),JSON.stringify({maxima:{hp:Math.max(...hp.values()),en:Math.max(...[raw,...Object.values(raw.roster)].map(d=>d.unit.stats.en))},reference:compact(reference),facilities:art,units}));
manifest.files=[...files.values()];fs.writeFileSync(path.join(root,'data/import-manifest.json'),JSON.stringify(manifest));
console.log(`Imported ${Object.keys(art).length} facilities and ${Object.keys(units).length} UI records`);