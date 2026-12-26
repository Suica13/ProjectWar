import { applyCityRuins } from './city-ruins.mjs';
﻿import fs from 'node:fs';import path from 'node:path';import crypto from 'node:crypto';
import {NEWCITY_MAP} from 'file:///F:/ProjectWar/public/newcity-map.js';
const root=path.resolve(import.meta.dirname,'..'),source='F:/ProjectWar/public/assets';
if(fs.existsSync(path.join(root,'maps/HK_CITY/HK_CITY.tmx'))){
 console.log('Hong Kong uses the local TMX. Rebuild with python tools/convert_hk.py and tools/bake_hk.gd.');
 process.exit(0);
}
const map=structuredClone(NEWCITY_MAP),manifest=JSON.parse(fs.readFileSync(path.join(root,'data/import-manifest.json'))),files=new Map(manifest.files.map(f=>[f.file,f]));
for(const item of [...map.terrainChunks,...map.sprites])for(const file of [item.file,item.destroyedFile].filter(Boolean)){const bytes=fs.readFileSync(path.join(source,file));fs.mkdirSync(path.dirname(path.join(root,'assets',file)),{recursive:true});fs.writeFileSync(path.join(root,'assets',file),bytes);files.set(file,{file,sha256:crypto.createHash('sha256').update(bytes).digest('hex')});}
applyCityRuins(map);
fs.writeFileSync(path.join(root,'data/new_city.json'),JSON.stringify(map));manifest.files=[...files.values()];fs.writeFileSync(path.join(root,'data/import-manifest.json'),JSON.stringify(manifest));console.log(`Imported live NEWCITY_MAP: ${map.sprites.length} sprites, ${map.obstacles.length} obstacles`);
