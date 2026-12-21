import assert from 'node:assert/strict';
import fs from 'node:fs';
import path from 'node:path';
import {catalogHp, importedHp} from '../tools/unit-durability.mjs';

const root = path.resolve(import.meta.dirname, '../data');
const unit = hp => ({id:'fixture', sourceStats:{hp}, stats:{hp:77777}});
assert.equal(importedHp(unit(15000)), 32500);
assert.equal(importedHp(unit(12499)), 28500);
assert.equal(importedHp(unit(12500)), 29000);
assert.equal(importedHp(unit(12501)), 29000);
assert.equal(importedHp(unit(12500), 34800), 34800);
assert.throws(() => importedHp({id:'missing',stats:{hp:77777}}), /Missing original HP/);
const read = file => JSON.parse(fs.readFileSync(file, 'utf8'));
const hp = new Map();
for (const file of fs.readdirSync(path.join(root,'units')).filter(f=>f.endsWith('.json'))) {
  const target = path.join(root, 'units', file);
  const data = read(target);
  const model = data.variants[0].unit;
  assert.equal(catalogHp(target,model), model.stats.hp, data.id);
  hp.set(data.id, model.stats.hp);
}
const menu = read(path.join(root,'menu_reference.json'));
assert.equal(menu.reference.stats.hp, hp.get('RX_78_2'));
assert.equal(menu.maxima.hp, Math.max(...hp.values()));
assert.equal(read(path.join(root,'gm.json')).unit.stats.hp, hp.get('RGM_79'));
console.log('Durability rounding and reimport checks passed for', hp.size, 'units');
