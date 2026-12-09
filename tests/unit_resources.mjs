import fs from 'node:fs';
import path from 'node:path';
import assert from 'node:assert/strict';
import {execFileSync} from 'node:child_process';
import {readUnit,packResources,resolveResources,runtimeData,prepareVisuals,formatJson} from '../tools/unit-resources.mjs';
const root=path.resolve(import.meta.dirname,'..');
let count=0;
for(const file of fs.readdirSync(path.join(root,'data/units')).filter(f=>f.endsWith('.json'))){
 const loaded=readUnit(path.join(root,'data/units',file));
 const original=JSON.parse(execFileSync('git',['-c','safe.directory='+root.replaceAll('\\','/'),'show','HEAD:data/units/'+file],{cwd:root,maxBuffer:16*1024*1024,encoding:'utf8'}));
 assert.deepEqual(loaded,runtimeData(resolveResources(original)),file);
 const packed=packResources(prepareVisuals(loaded));
 assert.deepEqual(resolveResources(packed),loaded,file+' roundtrip');
 assert.deepEqual(packResources(packed),packed,file+' idempotence');
 count++;
}
console.log('PASS exact original data and resource roundtrip: '+count+' units');

const fixture={id:'test',variants:[
 {id:'base',unit:{},weapons:[{id:'rifle',damage:1},{id:'rifle',damage:2},{id:'saber'}],loadout:{library:{Rifle:{index:1}},default_main:[1,2],default_secondary:[0],main_options:[[0,1],[2]],secondary_options:[[0]]}},
 {id:'alternate',unit:{},weapons:[{id:'rifle',damage:1},{id:'rifle',damage:2},{id:'saber'}],loadout:{library:{Rifle:{index:0}},default_main:[0,2],default_secondary:[1],main_options:[[1,0],[2]],secondary_options:[[1]]}}
]};
const packed=packResources(fixture);
assert.deepEqual(packed.variants[0].loadout.default_main,['rifle#2','saber']);
assert.equal(packed.variants[0].loadout.library.Rifle.weapon,'rifle#2');
assert.deepEqual(resolveResources(packed),fixture);
assert.deepEqual(packResources(packed),packed);
assert.throws(()=>resolveResources({...packed,variants:[{...packed.variants[0],loadout:{default_main:['missing']}}]}),/Unknown weapon/);
const formatted=formatJson(packed);
assert.ok(formatted.includes('["rifle#2", "saber"]'));
assert.deepEqual(JSON.parse(formatted),packed);
console.log('PASS duplicate weapon IDs, inherited slot overrides, invalid references, compact formatting');
