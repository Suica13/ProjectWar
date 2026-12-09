import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {packResources,resolveResources} from '../tools/unit-resources.mjs';
import {assetPath} from '../tools/asset-paths.mjs';
const root=path.resolve(import.meta.dirname,'..');
const files=folder=>fs.readdirSync(folder,{withFileTypes:true}).flatMap(e=>e.isDirectory()?files(path.join(folder,e.name)):[path.join(folder,e.name)]);
const hashed=/[a-f0-9]{16,}/;
for(const folder of ['assets','data'])for(const file of files(path.join(root,folder)))assert.ok(!hashed.test(path.basename(file)),file);
let refs=0;
function scan(value){
 if(typeof value==='string'&&value.startsWith('res://data/library/')){
  assert.ok(!hashed.test(value),value);assert.ok(fs.existsSync(path.join(root,value.slice(6))),value);refs++;
 }else if(Array.isArray(value))value.forEach(scan);
 else if(value&&typeof value==='object')Object.values(value).forEach(scan);
}
for(const file of files(path.join(root,'data')).filter(f=>f.endsWith('.json')))scan(JSON.parse(fs.readFileSync(file,'utf8')));
const aliases=JSON.parse(fs.readFileSync(path.join(root,'tools/asset-paths.json'),'utf8'));
for(const [source,target] of Object.entries(aliases)){
 assert.equal(assetPath(source),target);assert.ok(!hashed.test(target));assert.ok(fs.existsSync(path.join(root,'assets',target)));
}
// Distinct same-ID configurations must survive save, and repeated saves reuse files.
const input={weapons:[{id:'naming_test',damage:13},{id:'naming_test',damage:17}]};
const packed=packResources(input);
assert.equal(packed.weapons[0].$resource,packed.weapons[1].$resource);
assert.equal(packed.weapons[1].overrides.damage,17);
assert.deepEqual(resolveResources(packed),input);
assert.deepEqual(packResources(input),packed);
for(const ref of packed.weapons)assert.ok(!hashed.test(ref.$resource));
let maps=0;
for(const file of files(path.join(root,'data/maps')).filter(f=>f.endsWith('.json'))){
 const map=JSON.parse(fs.readFileSync(file,'utf8'));if(!map.id)continue;
 for(const ref of [map.preview,...[...(map.terrainChunks||[]),...(map.sprites||[])].flatMap(x=>[x.file,x.destroyedFile])].filter(Boolean)){
  assert.ok(!hashed.test(ref),ref);assert.ok(fs.existsSync(path.join(root,ref.startsWith('res://')?ref.slice(6):'assets/'+ref)),ref);
 }
 maps++;
}
console.log(`PASS readable filenames; ${refs} resource links; ${Object.keys(aliases).length} source aliases; ${maps} maps; collision-safe save/reuse`);
