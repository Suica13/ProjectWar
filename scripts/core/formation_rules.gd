extends Node
# Shared rules only. The relay provides Catalog.model() from a compact index,
# the game overrides loadout_cost() to resolve the local hangar and parts.
const Factions = preload("res://scripts/core/faction_rules.gd")
var formation: Array = []
var room: Dictionary = {}
func has_faction_units(rules: Dictionary) -> bool:
	return not rules.get("training", false) and rules.get("submode", "order") != "expedition"

func formation_eligibility(slots: Array, rules: Dictionary, team: int, submitted := false) -> Dictionary:
	var entries: Array = []
	var total := 0
	var active_cost := 0
	var unit_limit := int(rules.get("unit_cost_limit", 0))
	var formation_limit := int(rules.get("formation_cost_limit", 0))
	var faction_key: String = Factions.team_key(rules, team)
	for index in range(slots.size()):
		var config: Dictionary = slots[index] if slots[index] is Dictionary else {}
		var enabled: bool = config.get("enabled", false) == true
		var reasons: Array[String] = []
		var cost := 0
		if enabled:
			var unit_id := str(config.get("unit", ""))
			if not Catalog.index.has(unit_id):
				reasons.append("unit_missing")
			else:
				cost = int(Catalog.model(config).cost) if submitted else loadout_cost(config)
				if unit_limit > 0 and cost > unit_limit: reasons.append("unit")
				if rules.get("faction", false) and not Factions.matches(Catalog.index[unit_id].tags, faction_key): reasons.append("faction")
			total += cost
		var allowed := enabled and reasons.is_empty()
		if allowed: active_cost += cost
		entries.append({"index": index, "enabled": enabled, "cost": cost, "reasons": reasons, "allowed": allowed, "budget_disabled": false})
	var over_budget := formation_limit > 0 and total > formation_limit
	if over_budget:
		for entry in entries:
			if entry.enabled: entry.reasons.append("formation")
		# Match the original deployment priority: remove slots 3, 4, 2, then 1.
		for index in [2, 3, 1, 0]:
			if active_cost <= formation_limit or index >= entries.size(): break
			var entry: Dictionary = entries[index]
			if entry.allowed:
				entry.allowed = false
				entry.budget_disabled = true
				active_cost -= int(entry.cost)
	return {"entries": entries, "total": total, "active_cost": active_cost, "over_budget": over_budget,
		"available": entries.filter(func(entry): return entry.allowed)}

func formation_reason_text(reason: String, entry: Dictionary = {}, rules: Dictionary = room, team: int = -1) -> String:
	var actual_team := int(rules.get("player_team", 0)) if team < 0 else team
	match reason:
		"stage": return TranslationServer.translate("当前阶段 COST 上限 %d") % int(entry.stage_limit)
		"unit": return "单位 COST 超出上限 (%d / %d)" % [int(entry.get("cost", 0)), int(rules.get("unit_cost_limit", 0))]
		"formation": return "编组 COST 超出上限"
		"faction": return "阵营不符合 (%s)" % Factions.title(Factions.team_key(rules, actual_team))
		"unit_missing": return "单位不存在"
	return ""

func formation_issues(member: Dictionary = {}, rules: Dictionary = room) -> Array:
	var submitted := not member.is_empty()
	var slots: Array = member.get("formation", []) if submitted else formation
	var team := int(member.team) if submitted else int(rules.get("player_team", 0))
	var result: Dictionary = formation_eligibility(slots, rules, team, submitted)
	var issues: Array = []
	if result.available.is_empty() and not slots.any(func(slot): return slot is Dictionary and slot.get("enabled", false)): issues.append("至少编入一台机体")
	for entry in result.entries:
		for reason in entry.reasons:
			if reason == "formation": continue
			issues.append("槽 %d %s" % [int(entry.index) + 1, formation_reason_text(reason, entry, rules, team)])
	if result.over_budget: issues.append("编组总 COST %d 超出房间上限 %d" % [int(result.total), int(rules.get("formation_cost_limit", 0))])
	return issues


func loadout_cost(config: Dictionary) -> int:
	return int(Catalog.model(config).cost)
