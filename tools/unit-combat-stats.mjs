// Apply only at the import boundary. Never feed saved Godot unit data back through this conversion.
// Legacy ProjectWar files already have half the original MOD percentage defenses.
export function importedCombatStats(source, { rawMod = false } = {}) {
  const attackBonuses = {...source.attackBonuses};
  const defenses = structuredClone(source.defenses ?? {});
  for (const type of ['shell', 'beam']) {
    attackBonuses[type] = Number(attackBonuses[type] ?? 0) + 10;
  }
  for (const type of ['shell', 'beam', 'melee', 'dp', 'sp']) {
    const defense = defenses[type] ??= {flat: 0};
    defense.percent = Number(defense.percent ?? 0) / (rawMod ? 2 : 1) + 10;
  }
  return {attackBonuses, defenses};
}
