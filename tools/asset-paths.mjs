import fs from 'node:fs';
const aliases=JSON.parse(fs.readFileSync(new URL('./asset-paths.json',import.meta.url),'utf8'));
// Source names remain in this import-only map; runtime paths are readable.
export function assetPath(value){
 if(aliases[value])return aliases[value];
 if(/[a-f0-9]{16,}/.test(value))throw Error('Add a readable source alias in tools/asset-paths.json: '+value);
 return value;
}
export function runtimeAssetPath(value){
 if(typeof value!=='string')return value;
 return value.replace(/shared\/equipment\/[a-f0-9]{64}\.[a-z0-9]+/g,assetPath);
}
