import {cleanWeapon} from './weapon-schema.mjs';
import {alignMobility} from './mobility-units.mjs';
import fs from 'node:fs';
import path from 'node:path';
import {isDeepStrictEqual} from 'node:util';
import {runtimeAssetPath} from './asset-paths.mjs';
const root=path.resolve(import.meta.dirname,'..');
const base='res://data/library/';
export const skillGrades=JSON.parse(fs.readFileSync(path.join(root,'data/skill_grades.json'),'utf8'));
const metadata=new Set(["costIncrement", "nativeTiming", "sourceSkeleton", "balanceSource", "sourceName", "levelSource", "legacyBalance", "nativeLayoutRevision", "nativeCombatRevision", "accuracyDefaultsVersion", "mobilityModifierVersion", "resistanceImportVersion", "durabilityImportVersion", "energyImportVersion", "artilleryCostImportVersion"]);
for(const key of ["source", "sourceRig", "pilotRequirementSource", "unlock", "unlocks", "unlockUnits", "nativeMissileCycle", "nativeProjectile", "nativeProjectilePresentation", "balanceReference", "balanceTemplate", "balanceStatus", "sourceWeapons", "attack", "runtimeAnimations","sourceTrigger"])metadata.add(key);
const duelFields=new Set(["groundHeight", "dpMax", "dpRecoverySpeed", "dpRecoveryDelay", "staggerDuration", "dazeThresholdRate", "dazeDuration", "staggerRecoveryProtectionDuration", "boostFuelStartUse", "boostFuelUsePerSecond", "boostRecoverSpeed", "boostOverHeatRecoverSpeed"]);
const unitLegacy=new Set(["weapons", "weaponKits", "animations", "refits", "production", "defaultWeaponKit", "aiWeaponKits"]);
const safe=s=>String(s).replace(/[^a-zA-Z0-9_-]/g,'_').slice(0,64)||'resource';
export function resolveResources(value,stack=[]){
 if(Array.isArray(value))return value.map(v=>resolveResources(v,stack));
 if(!value||typeof value!=='object')return runtimeAssetPath(value);
 if(value.$visual){
  const spec=resolveResources({$resource:value.$visual},stack);
  return {...applyPatch(spec.layer,value.overrides||{}),$texturePath:spec.texturePath};
 }
 if(value.$resource){
  const ref=value.$resource;
  if(!ref.startsWith(base)||ref.includes('..')||stack.includes(ref))throw Error('Invalid resource '+ref);
  const resolved=resolveResources(JSON.parse(fs.readFileSync(path.join(root,ref.slice(6))),'utf8'),[...stack,ref]);
  return value.overrides?applyPatch(resolved,resolveResources(value.overrides,stack)):resolved;
 }
 const result=Object.fromEntries(Object.entries(value).map(([k,v])=>[k,resolveResources(v,stack)]));
 if(result.variants?.length){
  result.variants=result.variants.map(v=>v.$variant===0?applyPatch(result.variants[0],v.overrides):v);
  for(const variant of result.variants){
   if(variant.unit?.$unit===0)variant.unit=applyPatch(result.variants[0].unit,variant.unit.overrides);
  }
 }
 if(result.variants?.[0]?.unit){
  bindVisuals(result);
  for(const variant of result.variants){
   convertLoadout(variant,false);
   if(variant.transformed)convertLoadout(variant.transformed,false);
   for(const skill of variant.unit.abilities||[])if(skill.form)convertLoadout(skill.form,false);
  }
 }
 return result;
}
function resource(category,name,value){
 if(value?.$resource)return value;
 const packed=packResources(value);
 const stem=base+category+'/'+safe(name)+(category==='weapons'?'/weapon':'');
 let ref=stem+'.json',number=2;
 while(fs.existsSync(path.join(root,ref.slice(6)))){
  const existing=JSON.parse(fs.readFileSync(path.join(root,ref.slice(6)),'utf8'));
  if(isDeepStrictEqual(existing,packed))return {$resource:ref};
  if(category==='shields' && existing.id===packed.id){
   const patch=diff(existing,packed);
   const local=["layer","bindings","bindingMode","operableAfterBreak","requiredParts","blockChance","coverage","damagedArt"];
   const overrides=Object.fromEntries(Object.entries(patch).filter(([key])=>local.includes(key)));
   return Object.keys(overrides).length?{$resource:ref,overrides}:{$resource:ref};
  }
  if((category==='weapons'||(category==='abilities' && (Object.hasOwn(skillGrades,name) || ['EXAM','HADES'].includes(name)))) && existing.id===packed.id)
   return {$resource:ref,overrides:diff(existing,packed)};
  ref=stem+'_'+(number++)+'.json';
 }
 // A previous duplicate cleanup may leave gaps (e.g. Foo, Foo_3). Check
 // remaining siblings before filling a hole with an already packed resource.
 if(number>2 && category!=='weapons'){
  const directory=path.join(root,base.slice(6),category);
  const prefix=safe(name)+'_';
  for(const candidate of fs.readdirSync(directory)){
   if(!candidate.startsWith(prefix)||!/^\d+\.json$/.test(candidate.slice(prefix.length)))continue;
   if(parseInt(candidate.slice(prefix.length),10)<number)continue;
   const other=JSON.parse(fs.readFileSync(path.join(directory,candidate),'utf8'));
   if(isDeepStrictEqual(other,packed))return {$resource:base+category+'/'+candidate};
  }
 }
 const file=path.join(root,ref.slice(6));fs.mkdirSync(path.dirname(file),{recursive:true});
 fs.writeFileSync(file,formatJson(packed)+'\n',{flag:'wx'});
 return {$resource:ref};
}
export function packResources(value){
 if(Array.isArray(value))return value.map(packResources);
 if(!value||typeof value!=='object'||value.$resource)return runtimeAssetPath(value);
 value=cleanWeapon(structuredClone(value));
 if(value.loadout&&Array.isArray(value.weapons)){value=structuredClone(value);convertLoadout(value,true);}
 const result={};
 for(const [key,v] of Object.entries(value)){
  if(metadata.has(key))continue;
  if(['animations','runtimeAnimations'].includes(key)&&v&&!Array.isArray(v)&&typeof v==='object')
   result[key]=Object.fromEntries(Object.entries(v).map(([name,clip])=>[name,typeof clip==='object'&&clip!==null?resource('animations',name,clip):clip]));
  else if(key==='shield' && v?.id && (v.art || v.integrated))result[key]=resource('shields',v.id,v);
  else if(key==='shields' && v && 'default_shield' in value)result[key]=Object.fromEntries(Object.entries(v).map(([id,s])=>[id,resource('shields',id,s)]));
  else if(['weapons','skills','abilities'].includes(key)&&Array.isArray(v))result[key]=v.map(item=>typeof item==='object'&&item!==null?resource(key,item.id||key,item):item);
  else if(key==='godotMotion'&&v&&typeof v==='object')result[key]=resource('motions','motion',v);
  else if(['audio','presentation','effects'].includes(key)&&v&&typeof v==='object')result[key]=Object.fromEntries(Object.entries(v).map(([name,item])=>[name,typeof item==='object'&&item!==null?resource(key,name,item):item]));
  else result[key]=packResources(v);
 }
 cleanWeapon(result);
 if(result.duel)result.duel=Object.fromEntries(Object.entries(result.duel).filter(([key])=>duelFields.has(key)));
 if(result.library&&result.layers)for(const entry of Object.values(result.library))delete entry.layers;
 if(result.variants?.[0]?.unit){
  const base=result.variants[0];
  result.variants=result.variants.map((v,i)=>i===0||v.$variant===0?v:{$variant:0,id:v.id,overrides:diff(base,v)});
 }
 return result;
}
function diff(base,value){
 const patch={};
 for(const key of Object.keys(base))if(!(key in value))patch[key]={$delete:true};
 for(const [key,v] of Object.entries(value)){
  if(metadata.has(key))continue;
  if(JSON.stringify(base[key])===JSON.stringify(v))continue;
  patch[key]=v&&base[key]&&typeof v==='object'&&typeof base[key]==='object'&&!Array.isArray(v)&&!Array.isArray(base[key])?diff(base[key],v):v;
 }
 return patch;
}
function applyPatch(base,patch){
 const result=structuredClone(base);
 for(const [key,v] of Object.entries(patch)){
  if(v?.$delete===true)delete result[key];
  else result[key]=v&&result[key]&&typeof v==='object'&&typeof result[key]==='object'&&!Array.isArray(v)&&!Array.isArray(result[key])?applyPatch(result[key],v):v;
 }
 return result;
}
export function readUnit(file){return resolveResources(JSON.parse(fs.readFileSync(file,'utf8')));}
export function writeUnit(file,data){fs.writeFileSync(file,formatJson(packResources(prepareVisuals(runtimeData(data))))+'\n');}

let defaults;
export function setGlobalDefaults(value){defaults=value;}
function globalDefaults(){
 if(!defaults)defaults=resolveResources(JSON.parse(fs.readFileSync(path.join(root,'data/catalog.json'),'utf8')));
 return defaults;
}
export function runtimeData(value){
 if(Array.isArray(value))return value.map(runtimeData);
 if(!value||typeof value!=='object')return runtimeAssetPath(value);
 const unit=!!(value.skeleton&&value.materials);
 const result=Object.fromEntries(Object.entries(value).filter(([key])=>!metadata.has(key)&&!(unit&&unitLegacy.has(key))).map(([k,v])=>[k,runtimeData(v)]));
 cleanWeapon(result);
 if(result.duel)result.duel=Object.fromEntries(Object.entries(result.duel).filter(([key])=>duelFields.has(key)));
 if(result.library&&result.layers)for(const entry of Object.values(result.library))delete entry.layers;
 if(result.variants?.[0]?.unit){
  cleanPropulsion(result);
  result.originalMod=value.originalMod||{unit:value.id,file:value.variants[0].unit.source||''};
  alignMobility(result);
  for(const key of ['audio','presentation']){
   const custom=Object.fromEntries(Object.entries(result[key]||{}).filter(([k,v])=>JSON.stringify(v)!==JSON.stringify(runtimeData(globalDefaults()[key]?.[k]))));
   if(Object.keys(custom).length)result[key]=custom;else delete result[key];
  }
 }
 return result;
}

const visualIndexFile=path.join(root,'data/weapon_visuals.json');
let visualIndex;
function visualDefaults(){
 if(!visualIndex)visualIndex=fs.existsSync(visualIndexFile)?JSON.parse(fs.readFileSync(visualIndexFile,'utf8')):{};
 return visualIndex;
}
function bindLayers(unit,layers){
 for(const layer of layers||[])if(layer.$texturePath){unit.materials.textures[layer.texture]=layer.$texturePath;delete layer.$texturePath;}
}
function bindVisuals(value){
 if(Array.isArray(value)){value.forEach(bindVisuals);return;}
 if(!value||typeof value!=='object')return;
 if(value.unit?.materials){bindLayers(value.unit,value.unit.layers);bindLayers(value.unit,value.loadout?.layers);}
 Object.values(value).forEach(bindVisuals);
}
export function prepareVisuals(data){
 const result=structuredClone(data);const index=visualDefaults();
 function visit(value){
  if(Array.isArray(value)){value.forEach(visit);return;}
  if(!value||typeof value!=='object')return;
  const unit=value.unit;
  if(unit?.materials?.textures){
   const textures=unit.materials.textures;const moved=new Set();
   function extract(layers){return layers?.map(layer=>{
    const weaponLayer=layer.name?.startsWith('Armory_')||layer.name?.includes('_NotUsing')||layer.equipmentOwners?.length||layer.visibleWhen?.heldWeapon!==undefined||layer.weaponVisual||(value.weapons||[]).some(w=>layer.name===w.id||layer.name===w.muzzle?.layer);
    if(layer.$visual||!weaponLayer||!textures[layer.texture])return layer;
    const texturePath=textures[layer.texture],key=layer.name+'|'+texturePath;
    if(!index[key]){const owners=(value.weapons||[]).map(w=>w.id).filter(id=>id!=='none'&&layer.name.includes(id)).sort((a,b)=>b.length-a.length);const owner=layer.visibleWhen?.heldWeapon||owners[0]||'_attachments';index[key]=resource('weapons/'+safe(owner)+'/visuals',layer.name,{layer,texturePath});}
    const baseline=resolveResources(index[key]);const overrides=diff(baseline.layer,layer);
    moved.add(layer.texture);
    return {$visual:index[key].$resource,...(Object.keys(overrides).length?{overrides}:{})};
   });}
   if(unit.layers)unit.layers=extract(unit.layers);
   if(value.loadout?.layers)value.loadout.layers=extract(value.loadout.layers);
   for(const key of moved)delete textures[key];
  }
  Object.values(value).forEach(visit);
 }
 visit(result);
 fs.writeFileSync(visualIndexFile,JSON.stringify(index,null,2)+'\n');
 return result;
}

// Names are a disk format only; gameplay continues to receive numeric slots.
function weaponNames(weapons){
 const ids=weapons.map(w=>String(resolveResources(w).id));
 const seen=new Map();
 const names=ids.map(id=>{const occurrence=(seen.get(id)||0)+1;seen.set(id,occurrence);return ids.filter(x=>x===id).length>1?id+'#'+occurrence:id;});
 if(new Set(names).size!==names.length)throw Error('Ambiguous weapon names');
 return names;
}
function convertLoadout(variant,toNames){
 if(!variant.loadout||!Array.isArray(variant.weapons))return;
 const names=weaponNames(variant.weapons),loadout=variant.loadout;
 function convert(value){
  if(Array.isArray(value))return value.map(convert);
  if(toNames){if(typeof value==='string')return value;if(!Number.isInteger(value)||!names[value])throw Error('Invalid weapon slot '+value);return names[value];}
  if(typeof value==='number')return value;
  const index=names.indexOf(value);if(index<0)throw Error('Unknown weapon '+value);return index;
 }
 for(const key of ['default_main','default_secondary','main_options','secondary_options'])if(key in loadout)loadout[key]=convert(loadout[key]);
 for(const entry of Object.values(loadout.library||{})){
  if(toNames&&'index' in entry){entry.weapon=convert(entry.index);delete entry.index;}
  else if(!toNames&&'weapon' in entry){entry.index=convert(entry.weapon);delete entry.weapon;}
 }
}
export function formatJson(value,depth=0){
 const pad='  '.repeat(depth),indent=pad+'  ';
 if(Array.isArray(value)){
  if(value.every(v=>v===null||typeof v!=='object'))return '['+value.map(v=>JSON.stringify(v)).join(', ')+']';
  return '[\n'+value.map(v=>indent+formatJson(v,depth+1)).join(',\n')+'\n'+pad+']';
 }
 if(value&&typeof value==='object'){
  const entries=Object.entries(value);if(!entries.length)return '{}';
  return '{\n'+entries.map(([k,v])=>indent+JSON.stringify(k)+': '+formatJson(v,depth+1)).join(',\n')+'\n'+pad+'}';
 }
 return JSON.stringify(value);
}

// These legacy sprite layers are already skipped by gm_visual; jets use shaders.
export function cleanPropulsion(document){
 const removed=new Set(),used=new Set();
 function layers(value){
  if(!value||typeof value!=='object')return;
  if(Array.isArray(value.layers))value.layers=value.layers.filter(layer=>{
   if(String(layer.name||'').includes('Boost')){if(layer.texture)removed.add(layer.texture);return false;}
   if(layer.texture)used.add(layer.texture);return true;
  });
  if(value.unit&&Array.isArray(value.weapons))delete value.exhausts;
  Object.values(value).forEach(layers);
 }
 function textures(value){
  if(!value||typeof value!=='object')return;
  if(value.textures&&typeof value.textures==='object')for(const key of removed)if(!used.has(key))delete value.textures[key];
  Object.values(value).forEach(textures);
 }
 layers(document);textures(document);return document;
}
