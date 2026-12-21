extends RefCounted
static var definition: Dictionary = {}
static func data() -> Dictionary:
	if definition.is_empty(): definition = JSON.parse_string(FileAccess.get_file_as_string("res://data/technology.json"))
	return definition
static func project(id: String) -> Dictionary:
	for item in data().projects:
		if item.id == id: return item
	return {}
static func normalize(raw: Dictionary) -> Dictionary:
	var state := {"points": {}, "completed": [], "unlocked_units": [], "resources": {}, "completed_missions": raw.get("completed_missions", []).duplicate(), "task_flags": raw.get("task_flags", []).duplicate(), "parts": raw.get("parts", {}).duplicate(true)}
	for faction in data().factions: state.points[faction] = maxi(0, int(raw.get("points", {}).get(faction, 0)))
	for faction in raw.get("points", {}):
		if not state.points.has(faction): state.points[faction] = maxi(0, int(raw.points[faction]))
	for resource in ["credits", "materials"]: state.resources[resource] = maxi(0, int(raw.get("resources", {}).get(resource, 0)))
	for item in data().projects:
		if item.id in raw.get("completed", []): state.completed.append(item.id)
		elif not raw.has("completed"):
			var old := clampi(int(raw.get("progress", {}).get(item.id, 0)), 0, int(item.cost))
			if old >= int(item.cost): state.completed.append(item.id)
			else: state.points[item.faction] += old
	for item in data().projects:
		if item.get("initial", false):
			if not item.id in state.completed: state.completed.append(item.id)
		if item.id in state.completed:
			for unit in item.units:
				if not unit in state.unlocked_units: state.unlocked_units.append(unit)
	for id in raw.get("unlocked_units", []):
		if id is String and not id in state.unlocked_units: state.unlocked_units.append(id)
	return state
static func completed(state: Dictionary, id: String) -> bool:
	return id in state.get("completed", [])
static func available(state: Dictionary, id: String) -> bool:
	var item := project(id)
	if item.is_empty() or completed(state, id): return false
	for parent in item.requires:
		if not completed(state, str(parent)): return false
	return true
static func requirements(state: Dictionary, id: String, owned: Array = []) -> Array:
	var item := project(id)
	var rows: Array = []
	if item.is_empty(): return rows
	for parent in item.requires:
		rows.append({"group": "prerequisite", "name": str(project(parent).get("name", parent)), "have": int(completed(state, parent)), "need": 1})
	for condition in item.get("conditions", []):
		var have := 0
		var key := str(condition.get("id", ""))
		match str(condition.get("type", "")):
			"unit": have = owned.filter(func(unit): return str(unit.get("unit", "")) == key).size()
			"mission": have = int(key in state.get("completed_missions", []))
			"task_flag": have = int(key in state.get("task_flags", []))
		rows.append({"group": "condition", "name": str(condition.get("name", key)), "have": have, "need": maxi(1, int(condition.get("count", 1)))})
	rows.append({"group": "cost", "key": "points", "name": "科技点", "have": int(state.points.get(item.faction, 0)), "need": int(item.cost)})
	for key in ["credits", "materials"]:
		rows.append({"group": "cost", "key": key, "name": "金币" if key == "credits" else "物资", "have": int(state.get("resources", {}).get(key, 0)), "need": maxi(0, int(item.get("costs", {}).get(key, 0)))})
	return rows
static func can_develop(state: Dictionary, id: String, owned: Array = []) -> bool:
	if not available(state, id): return false
	for row in requirements(state, id, owned):
		if row.have < row.need: return false
	return true
static func develop(state: Dictionary, id: String, owned: Array = []) -> Dictionary:
	if not can_develop(state, id, owned): return {"ok": false, "message": "项目已开发，或前置科技、额外条件、研发消耗尚未满足"}
	var item := project(id)
	state.points[item.faction] -= int(item.cost)
	for key in ["credits", "materials"]: state.resources[key] -= maxi(0, int(item.get("costs", {}).get(key, 0)))
	state.completed.append(id)
	var unlocked: Array = []
	for unit in item.units:
		if not unit in state.unlocked_units: state.unlocked_units.append(unit); unlocked.append(unit)
	return {"ok": true, "spent": int(item.cost), "unlocked": unlocked}
