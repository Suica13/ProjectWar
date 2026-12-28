import {importedCombatStats} from './unit-combat-stats.mjs';
import {catalogHp} from './unit-durability.mjs';
import {assetPath} from './asset-paths.mjs';
import {writeUnit,packResources,setGlobalDefaults} from './unit-resources.mjs';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
import {unitData,mainSlots,secondarySlots,loadoutCost} from 'file:///F:/ProjectWar/public/catalog.js';
const root=path.resolve(import.meta.dirname,'..'), source='F:/ProjectWar/public/assets';
const data=JSON.parse(fs.readFileSync(path.join(source,'rgm79.json')));
const manifest=new Map(JSON.parse(fs.readFileSync(path.join(root,'data/import-manifest.json'))).files.map(f=>[f.file,f]));
const missing=new Set();
function asset(value,base=''){
 if(!value||typeof value!=='string')return value;
 if(value.startsWith('res://'))return value;
 const raw=value.replace(/^@\//,'').replace(/^\/assets\//,'');
 const candidates=value.startsWith('@/')?[raw]:[path.posix.normalize(base+raw),raw.replace(/^(\.\.\/)+/,''),path.posix.normalize('effects/'+raw)];
 const relative=candidates.find(f=>!f.startsWith('../')&&fs.existsSync(path.join(source,f)));
 if(!relative){missing.add(base+value);return '';}
 const destination=assetPath(relative);
 if(!manifest.has(destination)){
  const bytes=fs.readFileSync(path.join(source,relative)),dest=path.join(root,'assets',destination);fs.mkdirSync(path.dirname(dest),{recursive:true});fs.writeFileSync(dest,bytes);
  manifest.set(destination,{file:destination,sha256:crypto.createHash('sha256').update(bytes).digest('hex')});
 }
 return 'res://assets/'+destination;
}
function media(value,base=''){
 if(Array.isArray(value))return value.map(v=>media(v,base));
 if(value&&typeof value==='object'){const out={};for(const [k,v]of Object.entries(value))out[k]=k==='attackTextures'?structuredClone(v):typeof v==='string'&&/\.(png|webp|jpg|jpeg|ogg|mp3|wav)$/i.test(v)?asset(v,base):media(v,base);return out;}
 return value;
}
fs.mkdirSync(path.join(root,'data/units'),{recursive:true});
setGlobalDefaults({audio:media(data.audio||{}),presentation:media(data.presentation||{})});
const catalog=[];
// Release decisions belong to the game, even when the upstream roster is older.
const catalogFile=path.join(root,'data/catalog.json');
const previousWip=new Map(fs.existsSync(catalogFile) ? JSON.parse(fs.readFileSync(catalogFile,'utf8')).units.map(u=>[u.id,u.wip]) : []);
for(const raw of [data,...Object.values(data.roster)]){
 if(!raw.unit.tags?.includes('0079T1'))continue;
 const id=raw.unit.id,base=unitData(data,id),kits=base.unit.weaponKits.filter(k=>!k.id.startsWith('__'));
 const file=path.join(root,'data/units',id+'.json');
 const wip=previousWip.get(id) ?? !!base.unit.wip;
 const hp=catalogHp(file,base.unit);
 const variants=[];
 for(const kit of kits){
  const m=unitData(data,{unitId:id,kit:kit.id});
  const unit=structuredClone(m.unit);
  unit.wip=wip;
  unit.stats.hp=hp;
  Object.assign(unit,importedCombatStats(m.unit));
  unit.materials.textures=Object.fromEntries(Object.entries(unit.materials.textures).map(([key,value])=>[key,asset(value,'units/'+id+'/')]));
  unit.materials.icon=unit.materials.textures[m.unit.materials.icon]||asset(m.unit.materials.icon,'units/'+id+'/textures/');
  const weapons=m.weapons.map(w=>({...media(w,'units/'+id+'/'),damage:w.damagePerShot??0,sound:media(w.sound,'units/'+id+'/')}));
  // Classify the named kit once. A secondary cannon or Panzerfaust on a rifle kit has no cost.
  const heavy = /火箭筒|加农|马哲拉顶炮/.test(kit.name);
  variants.push({id:kit.id,name:kit.name,
   boostSpeedDelta:kit.boostSpeedDelta??(heavy?-15:0),turnSpeedDelta:kit.turnSpeedDelta??(heavy?-30:0),
   cost:loadoutCost(data,id,kit.id)-Number(unit.stats.cost||0),unit,weapons,main_slots:mainSlots(m,kit.id),secondary_slots:secondarySlots(m,kit.id),skills:media(m.skills||[],'units/'+id+'/')});
 }
 const model={id,animations:base.animations,runtimeAnimations:base.runtimeAnimations||{},presentation:media(base.presentation||{}),audio:media(base.audio||{}),variants};
 writeUnit(file,model);
 catalog.push({id,wip,name:base.unit.name,tags:base.unit.tags,unit_tags:base.unit.unitTags||[],cost:base.unit.stats.cost,icon:variants[0]?.unit.materials.icon,file:'res://data/units/'+id+'.json',kits:variants.filter(v=>!v.id.startsWith('__')).map(v=>({id:v.id,name:v.name,cost:Number(v.unit.stats.cost||0)+v.cost})),vehicle:base.unit.vehicleController?.type||'mech'});
}
for(const file of ['maps/pvp/hq.png',...Array.from({length:12},(_,i)=>`ui/system-filter/${String(i+1).padStart(2,'0')}.png`),'effects/textures/DMG_1.png','effects/textures/DMG_2.png'])asset(file);
const effects=media(data.effects,'effects/');
const audio=media(data.audio);audio.tankMovement={file:asset('sounds/TankFoot_1.ogg'),volume:.075,remoteVolume:.6};
const music={menu:data.menuMusic.map(f=>asset(f)),battle:data.music.map(f=>asset(f)),
  battle_final:['res://assets/music/BGM_BATTLE_FINAL_01.mp3','res://assets/music/BGM_BATTLE_FINAL_02.mp3']};
const ui={};for(const file of fs.readdirSync(path.join(source,'ui')))if(/\.(png|webp|jpg)$/i.test(file))ui[file]=asset('ui/'+file);
fs.writeFileSync(path.join(root,'data/catalog.json'),JSON.stringify(packResources({era:'0079T1',units:catalog,effects,audio,music,ui,presentation:media(data.presentation||{})}),null,2));
fs.writeFileSync(path.join(root,'data/import-manifest.json'),JSON.stringify({source:'ProjectWar_Old 0.3.40',era:'0079T1',units:catalog.length,files:[...manifest.values()]},null,2));
fs.writeFileSync(path.join(root,'data/import-missing.json'),JSON.stringify([...missing],null,2));
console.log(JSON.stringify({units:catalog.length,variants:catalog.reduce((n,u)=>n+u.kits.length,0),assets:manifest.size,missing:missing.size,missingExamples:[...missing].slice(0,12)}));
