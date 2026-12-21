import fs from 'node:fs';
import path from 'node:path';

const modRoot = process.env.PROJECTWAR_MOD_ROOT || 'E:/RustedWarfare_Reunion/mods/units';

// stats.hp in the upstream ProjectWar catalog already includes its legacy bonus.
// Use MOD HP for a new import, and keep locally balanced HP on subsequent imports.
export function importedHp(unit, previousHp) {
  if (Number.isFinite(previousHp) && previousHp > 0) return previousHp;
  const file = unit.source && path.join(modRoot, unit.source);
  const native = file && fs.existsSync(file) && fs.readFileSync(file, 'utf8').match(/^\s*maxHp\s*:\s*([\d.]+)/mi);
  const base = native ? Number(native[1]) : unit.sourceStats?.hp;
  if (!Number.isFinite(base) || base <= 0) throw Error('Missing original HP for ' + unit.id);
  return Math.round((base * 1.5 + 10000) / 500) * 500;
}

export function catalogHp(file, unit) {
  const existing = fs.existsSync(file) ? JSON.parse(fs.readFileSync(file, 'utf8')) : null;
  return importedHp(unit, existing?.variants[0].unit.stats.hp);
}
