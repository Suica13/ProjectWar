extends RefCounted
# Use the deployed COST (including the kit), not just the chassis cost.
const HIGH_COST := 400

static func make_formation(ai, team: int, serial: int) -> Array:
	if not ai.formation_choices.has(team):
		var choices: Array = []
		var costs := PackedInt32Array()
		var faction: String = Session.Factions.team_key(Session.room, team)
		for entry in Catalog.entries:
			if entry.get("wip", false) or Session.room.get("faction", false) and not Session.Factions.matches(entry.tags, faction): continue
			for kit in entry.kits:
				var config: Dictionary = Session.default_config(entry.id)
				config.kit = kit.id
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
	var standard := PackedInt32Array()
	var high := PackedInt32Array()
	var cheapest := 2147483647
	for i in costs.size():
		if costs[i] > budget: continue
		if costs[i] >= HIGH_COST: high.append(i)
		else:
			standard.append(i)
			cheapest = mini(cheapest, costs[i])
	# Reserve three fieldable slots before drawing the one expensive pick.
	# If only high-tier units are legal, use a single one rather than four.
	var premium := -1
	if not high.is_empty():
		var reserve := 0 if standard.is_empty() else 3 * cheapest
		var affordable := PackedInt32Array()
		for i in high:
			if costs[i] + reserve <= budget: affordable.append(i)
		if not affordable.is_empty():
			premium = affordable[random.randi_range(0, affordable.size()-1)]
			budget -= costs[premium]
	var slots := 3 if premium >= 0 else 4
	if not standard.is_empty() and cheapest > 0: slots = mini(slots, floori(float(budget) / cheapest))
	var used := {}
	for slot in slots:
		if standard.is_empty(): break
		var limit := budget - (slots - slot - 1) * cheapest
		var eligible := PackedInt32Array()
		var fresh := PackedInt32Array()
		for i in standard:
			if costs[i] > limit: continue
			eligible.append(i)
			if not used.has(choices[i].unit): fresh.append(i)
		if not fresh.is_empty(): eligible = fresh
		if eligible.is_empty(): break
		# Bias towards cheaper choices without excluding mid-tier machines.
		var a := eligible[random.randi_range(0,eligible.size()-1)]
		var b := eligible[random.randi_range(0,eligible.size()-1)]
		var selected := a if costs[a] <= costs[b] else b
		used[choices[selected].unit] = true
		budget -= costs[selected]
		result.append(choices[selected].duplicate(true))
	if premium >= 0:
		# Stagger the high-cost slot across bots instead of synchronizing waves.
		result.insert(random.randi_range(0,result.size()),choices[premium].duplicate(true))
	while result.size() < 4: result.append({})
	return result
