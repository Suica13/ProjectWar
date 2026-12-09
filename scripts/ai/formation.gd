extends RefCounted
static func make_formation(ai, team: int, serial: int) -> Array:
	if not ai.formation_choices.has(team):
		var choices: Array = []
		var costs := PackedInt32Array()
		var faction: String = Session.Factions.team_key(Session.room, team)
		for entry in Catalog.entries:
			if entry.get("wip", false) or Session.room.get("faction", false) and not Session.Factions.matches(entry.tags, faction): continue
			for kit in entry.get("ai_kits", entry.kits) if not entry.get("ai_kits", []).is_empty() else entry.kits:
				var config: Dictionary = Session.default_config(entry.id)
				config.kit = kit.id
				config.ai_preset = true
				if not ai.terrain_eligible(Session.model(config).unit): continue
				var cost := Session.loadout_cost(config)
				var cap := int(Session.room.get("unit_cost_limit", 0))
				if cap <= 0 or cost <= cap: choices.append(config); costs.append(cost)
		ai.formation_choices[team] = choices; ai.formation_costs[team] = costs
	var result: Array = []
	var budget := int(Session.room.get("formation_cost_limit", 0))
	if budget <= 0: budget = 2147483647
	var random := RandomNumberGenerator.new()
	random.seed = 79000 + serial * 101 + team * 7
	var choices: Array = ai.formation_choices[team]
	var costs: PackedInt32Array = ai.formation_costs[team]
	for slot in range(4):
		var selected := -1
		if int(Session.room.get("formation_cost_limit",0)) <= 0:
			if not choices.is_empty(): selected = random.randi_range(0,choices.size()-1)
		else:
			var eligible := PackedInt32Array()
			for index in range(choices.size()):
				if costs[index] <= budget: eligible.append(index)
			if not eligible.is_empty(): selected = eligible[random.randi_range(0,eligible.size()-1)]
		if selected < 0: result.append({}); continue
		budget -= costs[selected]; result.append(choices[selected].duplicate(true))
	if result[0].is_empty() and not choices.is_empty(): result[0] = choices[0].duplicate(true)
	return result
