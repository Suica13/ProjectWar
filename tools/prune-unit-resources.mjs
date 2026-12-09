import fs from 'node:fs';
import path from 'node:path';
const root=path.resolve(import.meta.dirname,'..');
const library=path.join(root,'data/library');
const live=new Set();
function files(folder){return fs.readdirSync(folder,{withFileTypes:true}).flatMap(e=>e.isDirectory()?files(path.join(folder,e.name)):[path.join(folder,e.name)]);}
function scan(value){
 if(Array.isArray(value))return value.forEach(scan);
 if(!value||typeof value!=='object')return;
 if(value.$resource||value.$visual){
  const ref=value.$resource||value.$visual;
  if(!ref.startsWith('res://data/library/'))throw Error('Invalid resource '+ref);
  const file=path.resolve(root,ref.slice(6));
  if(!file.startsWith(library+path.sep))throw Error('Resource escapes library '+ref);
  if(!live.has(file)){live.add(file);scan(JSON.parse(fs.readFileSync(file,'utf8')));}
 }
 Object.values(value).forEach(scan);
}
for(const file of files(path.join(root,'data')).filter(f=>f.endsWith('.json')&&!f.startsWith(library+path.sep)))scan(JSON.parse(fs.readFileSync(file,'utf8')));
const unused=files(library).filter(f=>f.endsWith('.json')&&!live.has(f));
if(process.argv.includes('--apply'))for(const file of unused)fs.unlinkSync(file);
console.log(JSON.stringify({referenced:live.size,unreferenced:unused.length,removed:process.argv.includes('--apply')}));
