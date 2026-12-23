import {importedCombatStats} from './unit-combat-stats.mjs';
import {assetPath} from './asset-paths.mjs';
import {readUnit,writeUnit} from './unit-resources.mjs';
import fs from 'node:fs';import path from 'node:path';import crypto from 'node:crypto';
import {unitData,mainSlots,secondarySlots} from 'file:///F:/ProjectWar/public/catalog.js';
import {uiTerms} from 'file:///F:/ProjectWar/public/locale-ui.js';
import {equipmentTerms} from 'file:///F:/ProjectWar/public/locale-equipment.js';
const source='F:/ProjectWar/public/assets',root=path.resolve(import.meta.dirname,'..');
const original=JSON.parse(fs.readFileSync(source+'/rgm79.json')), manifest=JSON.parse(fs.readFileSync(root+'/data/import-manifest.json'));
const files=new Map(manifest.files.map(f=>[f.file,f])),missing=new Set();
function asset(v,base=''){
 if(!v||v.startsWith('res://'))return v;
 const raw=v.replace(/^@\//,''); const f=[raw,path.posix.normalize(base+raw),raw.replace(/^(\.\.\/)+/,'')].find(f=>!f.startsWith('../')&&fs.existsSync(source+'/'+f));
 if(!f){missing.add(base+v);return '';}
 const destination=assetPath(f);
 if(!files.has(destination)){const bytes=fs.readFileSync(source+'/'+f);fs.mkdirSync(path.dirname(root+'/assets/'+destination),{recursive:true});fs.writeFileSync(root+'/assets/'+destination,bytes);files.set(destination,{file:destination,sha256:crypto.createHash('sha256').update(bytes).digest('hex')});}
 return 'res://assets/'+destination;
}
function media(v,base='',key=''){
 if(typeof v==='string'&&/\.(png|webp|ogg|wav|mp3)$/i.test(v)&&!['texture','attackTextures'].includes(key))return asset(v,base);
 if(Array.isArray(v))return v.map(x=>media(x,base,key));
 if(v&&typeof v==='object'){const o={};for(const[k,x]of Object.entries(v))o[k]=k==='textures'?Object.fromEntries(Object.entries(x).map(([a,b])=>[a,asset(b,base)])):media(x,base,k);return o;}return v;
}
let forms=0;
for(const entry of JSON.parse(fs.readFileSync(root+'/data/catalog.json')).units){
 const f=root+'/data/units/'+entry.id+'.json',data=readUnit(f),base='units/'+entry.id+'/';
 for(const variant of data.variants){
  variant.unit.abilities=media(variant.unit.abilities||[],base);
  if(!variant.unit.abilities.some(a=>a.type==='transform'))continue;
  const m=unitData(original,{unitId:entry.id,kit:variant.id,transformed:true}),u=structuredClone(m.unit);
  u.stats.hp=variant.transformed?.unit?.stats.hp ?? variant.unit.stats.hp;
  Object.assign(u,importedCombatStats(m.unit));
  u.materials.textures=Object.fromEntries(Object.entries(u.materials.textures).map(([k,v])=>[k,asset(v,base)]));u.materials.icon=variant.unit.materials.icon;u.abilities=variant.unit.abilities;
  const weapons=m.weapons.map(w=>{const x=media(w,base);if(x.projectile?.texture)x.projectile.texture=asset(x.projectile.texture,base);if(x.projectile?.trail?.texture)x.projectile.trail.texture=asset(x.projectile.trail.texture,base);x.damage=w.damagePerShot??0;return x;});
  variant.transformed={unit:u,weapons,main_slots:mainSlots(m,variant.id),secondary_slots:secondarySlots(m,variant.id),animations:m.animations};forms++;
 }
 writeUnit(f,data);
 fs.mkdirSync(root+'/resources/units',{recursive:true});
 fs.writeFileSync(root+'/resources/units/'+entry.id+'.tres',`[gd_resource type="Resource" script_class="UnitDefinition" load_steps=2 format=3]\n[ext_resource type="Script" path="res://scripts/core/unit_definition.gd" id="1"]\n[resource]\nscript = ExtResource("1")\nunit_id = "${entry.id}"\nsource_path = "${entry.file}"\n`);
}
fs.writeFileSync(root+'/data/translations.json',JSON.stringify([...uiTerms,...equipmentTerms]));
manifest.files=[...files.values()];fs.writeFileSync(root+'/data/import-manifest.json',JSON.stringify(manifest,null,2));
fs.writeFileSync(root+'/data/forms-missing.json',JSON.stringify([...missing],null,2));console.log(JSON.stringify({forms,assets:files.size,missing:[...missing]}));