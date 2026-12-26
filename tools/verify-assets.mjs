import fs from 'node:fs';
import path from 'node:path';
import crypto from 'node:crypto';
const root = path.resolve(import.meta.dirname, '..');
const read = name => JSON.parse(fs.readFileSync(path.join(root, name), 'utf8'));
const manifest = read('data/import-manifest.json');
for (const entry of manifest.files) {
  const bytes = fs.readFileSync(path.join(root, 'assets', entry.file));
  if (crypto.createHash('sha256').update(bytes).digest('hex') !== entry.sha256) throw Error('Asset changed: ' + entry.file);
}
const gm = read('data/gm.json');
const map = read('data/new_city.json');
if (gm.unit.id !== 'RGM_79' || map.id !== 'NEWCITY_01' || map.obstacles.length !== 87 || map.terrainChunks.length !== (map.cityStyle === 'hongkong' ? 4 : 60)) throw Error('Unexpected import scope');
for (const resource of [...Object.values(gm.unit.materials.textures), ...gm.weapons.map(w=>w.sound)]) {
  if (!fs.existsSync(path.join(root, resource.replace('res://','')))) throw Error('Missing resource: ' + resource);
}
console.log(`PASS: ${manifest.files.length} original asset hashes, GM resource references, ${map.terrainChunks.length} terrain chunks, 87 obstacles.`);
