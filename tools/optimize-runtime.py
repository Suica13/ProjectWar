from pathlib import Path
p=Path('scripts/components/unit_abilities.gd');s=p.read_text(encoding='utf-8').replace('var actor\n','var actor\nvar by_type: Dictionary = {}\nvar by_id: Dictionary = {}\n',1)
a=s.index('func has_passive(');b=s.index('func reset()',a)
s=s[:a]+'''func has_passive(id: String) -> bool: return by_id.has(id)
func find_type(types: Array) -> Dictionary:
	for type in types:
		if by_type.has(type): return by_type[type]
	return {}
'''+s[b:]
s=s.replace('func reset() -> void:\n','func reset() -> void:\n\tby_type.clear(); by_id.clear()\n\tfor ability in actor.model.unit.get("abilities", []):\n\t\tby_id[ability.id] = ability\n\t\tif not by_type.has(ability.type): by_type[ability.type] = ability\n',1)
p.write_text(s,encoding='utf-8')
p=Path('scripts/components/weapon_controller.gd');s=p.read_text(encoding='utf-8').replace('var actor\n','var actor\nvar heat_specs: Array = []\n',1).replace('weapon_ready = []; reloads = []; heats = []; locked = []; barrels = []; actor.ammo = []','weapon_ready = []; reloads = []; heats = []; locked = []; barrels = []; actor.ammo = []; heat_specs = []').replace('\t\tactor.ammo.append(capacity(index))','\t\tactor.ammo.append(capacity(index))\n\t\theat_specs.append(weapon(index).get("heat"))').replace('var heat = weapon(index).get("heat")','var heat = heat_specs[index]');p.write_text(s,encoding='utf-8')
p=Path('scripts/combat_actor.gd');s=p.read_text(encoding='utf-8').replace('\tinvulnerable = 3.0','\tinvulnerable = 3.0\n\trender_accumulator = fmod(actor_id * 0.013, 1.0 / 30.0)',1);p.write_text(s,encoding='utf-8')