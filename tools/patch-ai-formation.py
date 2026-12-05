import json
from pathlib import Path
root=Path(r'F:/GodotProject/project-war')
p=root/'tools/import-catalog.mjs';s=p.read_text('utf-8');s=s.replace('catalog.push({id,name:base.unit.name,','catalog.push({id,wip:!!base.unit.wip,name:base.unit.name,');p.write_text(s,'utf-8')
p=root/'data/catalog.json';d=json.loads(p.read_text('utf-8'))
for e in d['units']:
 u=json.loads((root/'data/units'/f"{e['id']}.json").read_text('utf-8'))['variants'][0]['unit'];e['wip']=u.get('wip',False)
p.write_text(json.dumps(d,ensure_ascii=False,separators=(',',':')),'utf-8')
p=root/'scripts/ui/unit_browser.gd';s=p.read_text('utf-8').replace('text = entry.name','text = str(entry.name) + ("  [原作 WIP]" if entry.get("wip", false) else "")');p.write_text(s,'utf-8')
p=root/'scripts/battle_world.gd';s=p.read_text('utf-8').replace('var supply_idle: Dictionary = {}','var supply_idle: Dictionary = {}\nvar ai_formations: Dictionary = {}')
s=s.replace('point["radius"] = 220.0','point["radius"] = float(point.get("radius", 180.0))')
a=s.index('\t\t\tvar choices :=');b=s.index('\n\t\t\tactor.config = config',a)
s=s[:a]+'''\t\t\tvar config: Dictionary
			if actor.is_player:
				config = Session.formation.filter(func(item): return item.enabled)[0].duplicate(true)
			else:
				var roster: Array = ai.make_formation(team, index)
				ai_formations[actor.actor_id] = {"slots": roster, "ready": [0.0, 0.0, 0.0, 0.0], "active": 0}
				config = roster[0]
'''.rstrip()+s[b:]
s=s.replace('''			actor.position = spawn_position(actor.team, actor.spawn_index)
			actor.restore()
			actor.path = PackedVector2Array()''','''			var formation: Dictionary = ai_formations[actor.actor_id]
			for offset in range(1, 5):
				var next := (int(formation.active) + offset) % 4
				if formation.slots[next].is_empty() or float(formation.ready[next]) > elapsed: continue
				formation.active = next
				actor.position = spawn_position(actor.team, actor.spawn_index)
				actor.configure(formation.slots[next])
				actor.path = PackedVector2Array(); actor.path_refresh = 0
				ai.memory.erase(actor.actor_id)
				break''')
s=s.replace('\tscore[1 - actor.team] += 1','''	if ai_formations.has(actor.actor_id):
		var formation: Dictionary = ai_formations[actor.actor_id]
		formation.ready[int(formation.active)] = elapsed + Session.loadout_cost(actor.config) / 5.0
	score[1 - actor.team] += 1''')
s=s.replace('actor.position.distance_squared_to(Vector2(base.x, base.y)) < 260 * 260','actor.position.distance_squared_to(Vector2(base.x, base.y)) < pow(base_radius(base), 2)')
s+='''
func base_radius(base: Dictionary) -> float:
	return float(base.get("radius", Session.city.get("baseRadius", Session.city.points[0].get("radius", 200)))) * 2.5

func repair_destination(actor) -> Vector2:
	var result: Vector2 = spawn_origins[actor.team]
	var distance := INF
	for base in Session.city.bases:
		if int(base.owner) != actor.team: continue
		var point := Vector2(base.x, base.y)
		var cost: float = actor.position.distance_squared_to(point)
		if cost < distance: distance = cost; result = point
	return result
''';p.write_text(s,'utf-8')
p=root/'scripts/components/battle_ai.gd';s=p.read_text('utf-8').replace('var memory: Dictionary = {}','var memory: Dictionary = {}\nvar formation_choices: Dictionary = {}')
s=s.replace('var retreat: bool = actor.hp < actor.attributes.hp * 0.25 or actor.energy < 40','''var retreat: bool = state.get("retreat", false)
	if actor.hp < actor.attributes.hp * 0.25 or actor.energy < 40: retreat = true
	if actor.hp >= actor.attributes.hp * 0.95 and actor.energy >= actor.attributes.en * 0.9: retreat = false
	state.retreat = retreat''').replace('destination = world.spawn_origins[actor.team]','destination = world.repair_destination(actor)')
s=s.replace('\tworld.submit_command(actor.actor_id,','''	var repairing: bool = retreat and actor.position.distance_to(destination) < 350
	if repairing: move = Vector2.ZERO; fire = false; secondary = false; guard = false
	world.submit_command(actor.actor_id,''')
s=s.replace('"boost": not guard and','"boost": not repairing and not guard and')
s+='''
func make_formation(team: int, serial: int) -> Array:
	if not formation_choices.has(team):
		var choices: Array = []
		var faction := "EFSF" if team == 0 else "ZEON"
		for entry in Catalog.entries:
			if entry.get("wip", false) or not faction in entry.tags: continue
			for kit in entry.kits:
				var config: Dictionary = Session.default_config(entry.id)
				config.kit = kit.id
				var cost := Session.loadout_cost(config)
				var cap := int(Session.room.get("unit_cost_limit", 0))
				if cap <= 0 or cost <= cap: choices.append(config)
		formation_choices[team] = choices
	var result: Array = []
	var budget := int(Session.room.get("formation_cost_limit", 0))
	if budget <= 0: budget = 2147483647
	var random := RandomNumberGenerator.new()
	random.seed = 79000 + serial * 101 + team * 7
	for slot in range(4):
		var eligible: Array = formation_choices[team].filter(func(config): return Session.loadout_cost(config) <= budget)
		if eligible.is_empty(): result.append({}); continue
		var config: Dictionary = eligible[random.randi_range(0, eligible.size() - 1)].duplicate(true)
		budget -= Session.loadout_cost(config); result.append(config)
	if result[0].is_empty(): result[0] = Session.default_config("RGM_79" if team == 0 else "MS_06F")
	return result
''';p.write_text(s,'utf-8')