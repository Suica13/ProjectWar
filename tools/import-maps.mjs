import { applyCityRuins } from './city-ruins.mjs';
﻿import fs from 'node:fs';import path from 'node:path';import crypto from 'node:crypto';
import {PVP_MAPS} from 'file:///F:/ProjectWar/public/pvp-map-catalog.js';
const root=process.cwd(),src='F:/ProjectWar/public/assets',manifest=JSON.parse(fs.readFileSync('data/import-manifest.json')),files=new Map(manifest.files.map(f=>[f.file,f]));
function copy(file){if(!file||!fs.existsSync(path.join(src,file)))return;const bytes=fs.readFileSync(path.join(src,file));fs.mkdirSync(path.dirname(path.join(root,'assets',file)),{recursive:true});fs.writeFileSync(path.join(root,'assets',file),bytes);files.set(file,{file,sha256:crypto.createHash('sha256').update(bytes).digest('hex')});}
fs.mkdirSync('data/maps',{recursive:true});
const hkCity=fs.existsSync('maps/HK_CITY/HK_CITY.tmx') && fs.existsSync('data/maps/NEWCITY_01.json');
for(const original of PVP_MAPS){
 if(original.id==='NEWCITY_01' && hkCity) continue;
 // This map is now authored in Tiled, including its cover atlas and star layers.
 if(original.id==="ORBITAL_FRONT_3BASE" && fs.existsSync("data/maps/ORBITAL_FRONT_3BASE.json")) continue;
 const m=structuredClone(original);m.terrainChunks??=[]; // Headquarters are instantiated once by the native map scene.
if (['NEWCITY_01','DENSE_FOREST','DOANS_ISLAND'].includes(m.id)) {
 Object.assign(m, {weather:'clear,fog,rain,snow', weatherIntensity:0.85, timeMode:'cycle', timeOfDay:'random', dayLengthSeconds:1200});
}
m.obstacles=m.obstacles.filter(o=>!o.headquarters);m.sprites=m.sprites.filter(s=>!String(s.buildingId??'').startsWith('hq-'));
for(const item of [...m.terrainChunks,...m.sprites]){copy(item.file);copy(item.destroyedFile);}copy(m.preview);
if(m.id==="NEWCITY_01") applyCityRuins(m);
fs.writeFileSync('data/maps/'+m.id+'.json',JSON.stringify(m));}
for(const f of ['effects/water/EnterWater_1.png','effects/water/EnterWater_1.ogg'])copy(f);
// Keep the Godot project's Tiled maps when refreshing the older map pack.
const catalog=PVP_MAPS.filter(m=>m.id!=="ORBITAL_FRONT_3BASE").map(m=>({id:m.id,name:m.name,environment:m.environment??'ground',width:m.width,height:m.height}));
if(hkCity){
 const city=catalog.find(m=>m.id==='NEWCITY_01');
 if(city)city.name=JSON.parse(fs.readFileSync('data/maps/NEWCITY_01.json','utf8')).name;
}
for(const mapId of ['HK_XMAS','HK_NEWYEAR','ORBITAL_FRONT_3BASE','PVP_NY_1','PVP_RIVER_DAY','ODESSA_01','PVP_FOREST_PASS']){
 const localMap='data/maps/'+mapId+'.json';
 if(!fs.existsSync(localMap)||catalog.some(m=>m.id===mapId))continue;
 const {id,name,environment,width,height}=JSON.parse(fs.readFileSync(localMap,'utf8'));
 catalog.push({id,name,environment,width,height});
}
for(const row of catalog.filter(row=>row.name.startsWith('[M]'))){
 const map=JSON.parse(fs.readFileSync('data/maps/'+row.id+'.json','utf8'));
 if(map.bases.length!==4||[0,1].some(side=>map.bases.filter(b=>b.owner===side).length!==2))
  throw new Error(row.id+' requires two bases per team');
}
fs.writeFileSync('data/maps/catalog.json',JSON.stringify(catalog));
manifest.files=[...files.values()];fs.writeFileSync('data/import-manifest.json',JSON.stringify(manifest));console.log('Imported '+PVP_MAPS.length+' maps; '+files.size+' source assets');
