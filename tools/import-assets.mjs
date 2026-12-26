import { applyCityRuins } from './city-ruins.mjs';
import {importedCombatStats} from './unit-combat-stats.mjs';
import {catalogHp} from './unit-durability.mjs';
import {alignMobility} from './mobility-units.mjs';
import {clearWeaponPenalties} from './weapon-schema.mjs';
import {assetPath} from './asset-paths.mjs';
import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
const source = path.resolve(process.argv[2] || 'F:/ProjectWar/public/assets');
const root = path.resolve(import.meta.dirname, '..');
const data = JSON.parse(fs.readFileSync(path.join(source, 'rgm79.json')));
const map = JSON.parse(fs.readFileSync(path.join(source, 'maps/NEWCITY_01/map.json')));
const files = new Map();
function copy(relative) {
  relative = path.posix.normalize(relative);
  const destination = assetPath(relative);
  if (files.has(destination)) return;
  const bytes = fs.readFileSync(path.join(source, relative));
  const target = path.join(root, 'assets', destination);
  fs.mkdirSync(path.dirname(target), {recursive: true}); fs.writeFileSync(target, bytes);
  files.set(destination, {file: destination, sha256: crypto.createHash('sha256').update(bytes).digest('hex')});
}
const unit = alignMobility(structuredClone(data.unit));
Object.assign(unit, importedCombatStats(data.unit));
unit.stats.hp = catalogHp(path.join(root,'data/units',unit.id+'.json'),unit);
const textures = {};
for (const [key, value] of Object.entries(unit.materials.textures)) {
  const relative = value.startsWith('@/') ? value.slice(2) : path.posix.normalize('units/RGM_79/' + value);
  copy(relative); textures[key] = 'res://assets/' + assetPath(path.posix.normalize(relative));
}
unit.materials.textures = textures;
unit.layers = unit.layers.filter(layer => !layer.name.startsWith('Armory_'));
function asset(value, base='') {
  if(!value) return '';
  const relative=path.posix.normalize(base+value);
  copy(relative); return 'res://assets/'+assetPath(relative);
}
const effects={};
const needed=new Set(['Boost_Start','Explosion_Ground_1']);
const weapons=data.weapons.slice(0,5).map(original=>{
 const w=structuredClone(original);
 clearWeaponPenalties(w);
 w.damage=w.damagePerShot;
 w.sound=asset(w.sound?.file,'units/RGM_79/');
 w.icon=asset(w.icon);
 if(w.projectile){w.projectile.texture=asset(w.projectile.texture,'units/RGM_79/');if(w.projectile.trail?.texture)w.projectile.trail.texture=asset(w.projectile.trail.texture);}
 for(const id of [w.hitEffect,...(w.muzzleEffects||[]),...(w.meleeEffects||[]).flat()]) if(id)needed.add(id);
 return w;
});
for(const id of needed){
 if(!data.effects[id])throw new Error('Missing effect '+id);
 const e=structuredClone(data.effects[id]);
 e.texture=asset(e.texture,'effects/');
 e.sounds=(e.sounds||[]).map(v=>({...v,file:asset(v.file,'effects/')}));
 effects[id]=e;
}
const clips = Object.fromEntries(Object.entries(data.animations).filter(([key]) => !key.includes('__')));
for(const entry of [...map.terrainChunks, ...map.sprites]) { copy(entry.file); if(entry.destroyedFile) copy(entry.destroyedFile); }
const outMap = {...map}; delete outMap.layers; delete outMap.tilesets;
fs.writeFileSync(path.join(root,'data/gm.json'), JSON.stringify({unit, animations:clips, weapons, effects},null,2)+'\n');
applyCityRuins(outMap);
if(!fs.existsSync(path.join(root,'maps/HK_CITY/HK_CITY.tmx'))) fs.writeFileSync(path.join(root,'data/new_city.json'), JSON.stringify(outMap,null,2)+'\n');
fs.writeFileSync(path.join(root,'data/import-manifest.json'), JSON.stringify({source:'ProjectWar_Old / public/assets', unit:'RGM_79', map:'NEWCITY_01', files:[...files.values()]},null,2)+'\n');
console.log(`Imported ${files.size} assets, ${Object.keys(clips).length} clips, ${weapons.length} weapons, ${map.obstacles.length} obstacles.`);