import {assetPath} from './asset-paths.mjs';
import {readUnit,writeUnit} from './unit-resources.mjs';
import fs from 'node:fs';import path from 'node:path';import crypto from 'node:crypto';
import {unitData} from 'file:///F:/ProjectWar/public/catalog.js';
import {replacementKeys,secondaryReplacementKeys} from 'file:///F:/ProjectWar/public/weapon-loadout.js';
import {boundEquipment} from 'file:///F:/ProjectWar/public/equipment-bindings.js';
import {equipmentPenalties} from 'file:///F:/ProjectWar/public/equipment-penalties.js';
const root=path.resolve(import.meta.dirname,'..'),source='F:/ProjectWar/public/assets';
const original=JSON.parse(fs.readFileSync(source+'/rgm79.json')),catalog=JSON.parse(fs.readFileSync(root+'/data/catalog.json'));
const manifest=JSON.parse(fs.readFileSync(root+'/data/import-manifest.json')),files=new Map(manifest.files.map(f=>[f.file,f])),missing=new Set();
function asset(value,base=''){
 if(!value||value.startsWith('res://'))return value;
 const raw=value.replace(/^@\//,'');let file=[raw,base+raw,raw.replace(/^(\.\.\/)+/,'')].map(p=>path.posix.normalize(p)).find(p=>!p.startsWith('../')&&fs.existsSync(source+'/'+p));
 if(!file){missing.add(base+value);return '';}
 const destination=assetPath(file);
 if(!files.has(destination)){let bytes=fs.readFileSync(source+'/'+file);fs.mkdirSync(path.dirname(root+'/assets/'+destination),{recursive:true});fs.writeFileSync(root+'/assets/'+destination,bytes);files.set(destination,{file:destination,sha256:crypto.createHash('sha256').update(bytes).digest('hex')});}return 'res://assets/'+destination;
}
function media(value,base='',key=''){
 if(key==='attackTextures')return structuredClone(value);
 if(typeof value==='string'&&/\.(png|webp|jpg|ogg|wav|mp3)$/i.test(value))return asset(value,base);
 if(Array.isArray(value))return value.map(v=>media(v,base));
 if(value&&typeof value==='object')return Object.fromEntries(Object.entries(value).map(([k,v])=>[k,media(v,base,k)]));return value;
}
let configured=0;
for(const entry of catalog.units){
 const file=root+'/data/units/'+entry.id+'.json',data=readUnit(file),base=unitData(original,entry.id),folder='units/'+entry.id+'/';
 for(const variant of data.variants){
  const model=unitData(original,{unitId:entry.id,kit:variant.id}),spec=model.equipmentSpec;if(!spec)continue;
  const library={};
  for(const[key,item]of Object.entries(base.loadoutLibrary)){
   if(!item.weapon.tuning)continue;
   let index=variant.weapons.findIndex(w=>w.id===item.weapon.id);
   if(index<0){index=variant.weapons.length;variant.weapons.push({...media(item.weapon,folder),...equipmentPenalties(item.weapon),damage:item.weapon.damagePerShot??0});}
   library[key]={index,portable:!!item.portable,replaceable:!!item.replaceable,layers:item.layers,bindings:boundEquipment(base,key)};
  }
  const layers=base.unit.layers.map(layer=>({...structuredClone(layer),equipmentOwners:Object.entries(base.loadoutLibrary).filter(([,e])=>e.portable&&(e.layers.includes(layer.name)||layer.visibleWhen?.heldWeapon?.not===e.weapon.id||layer.name===e.weapon.id+'_NotUsing')).map(([k])=>k)}));
  const shields={};
  for(const key of new Set([base.shieldEquipment?.default,...(base.shieldEquipment?.candidates||[])].filter(Boolean))){let shield=base.shieldLibrary[key];shields[key]={...structuredClone(shield),...equipmentPenalties(shield),art:asset(shield.art,folder),bindings:boundEquipment(base,key,true)};
   if(['ZN_GattlingShield_Blue','ZN_GattlingShield_Brown'].includes(key)){
    shields[key].damagedArt=shields[key].art.replace(/\.png$/,'_Damaged.png');
    shields[key].operableAfterBreak=['ZN_MS_07B3_Minigun'];
   }
  }
  const indices=keys=>keys.map(k=>library[k]?.index).filter(i=>i!=null);
  variant.loadout={library,layers,groups:base.equipmentVisualGroups||[],shields,default_shield:spec.shield||'',default_main:indices(spec.keys),default_secondary:indices(spec.defaults.secondary),actions:spec.defaults.actions,
   main_options:spec.defaults.main.map((key,i)=>indices(replacementKeys(base,key,i,spec.defaults.mainOrders?.[i]??i+1))),
   secondary_options:spec.defaults.secondary.map((key,i)=>indices(secondaryReplacementKeys(base,key,spec.defaults.secondaryOrders?.[i]??i+1)))};
  configured++;
 }
 writeUnit(file,data);
}
manifest.files=[...files.values()];fs.writeFileSync(root+'/data/import-manifest.json',JSON.stringify(manifest,null,2));fs.writeFileSync(root+'/data/loadout-missing.json',JSON.stringify([...missing],null,2));console.log(JSON.stringify({configured,assets:files.size,missing:[...missing]}));