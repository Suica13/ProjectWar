import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {readUnit,writeUnit,runtimeData} from './unit-resources.mjs';
const root=path.resolve(import.meta.dirname,'..');
let before=0,after=0,count=0;
for(const folder of ['data/units','data/authored/units']){
 if(!fs.existsSync(path.join(root,folder)))continue;
 for(const name of fs.readdirSync(path.join(root,folder)).filter(n=>n.endsWith('.json'))){
  const file=path.join(root,folder,name),data=runtimeData(readUnit(file));before+=fs.statSync(file).size;
  writeUnit(file,data);assert.deepEqual(readUnit(file),data,name);after+=fs.statSync(file).size;count++;
 }
}
const file=path.join(root,'data/catalog.json');
const {packResources,resolveResources}=await import('./unit-resources.mjs');
const catalog=runtimeData(resolveResources(JSON.parse(fs.readFileSync(file,'utf8'))));
fs.writeFileSync(file,JSON.stringify(packResources(catalog),null,2)+'\n');
assert.deepEqual(resolveResources(JSON.parse(fs.readFileSync(file,'utf8'))),catalog);
console.log(JSON.stringify({count,before,after}));
