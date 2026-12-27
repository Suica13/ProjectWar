extends Node
signal settings_changed
signal room_chat_changed
signal task_rewards_granted
const Factions = preload("res://scripts/core/faction_rules.gd")
const PaintRules = preload("res://scripts/network/unit_paints.gd")
var room_messages: Array[String] = []
const SAVE_PATH := "user://offline_profile_v2.json"
const PRIMARY_IDS := ["EF_BeamSprayGun", "EF_90mmMG", "EF_HypeBazooka"]
const MODULE_NAMES := ["原版配置"]
var save_path := SAVE_PATH
var gm: Dictionary
var map_catalog: Array = preload("res://scripts/core/map_rules.gd").catalog()
var loaded_operation := ""
var city: Dictionary
var formation: Array = []
var formation_presets: Array = []
var active_formation := "default"
var room: Dictionary = {}
var last_result: Dictionary = {}
var save_error := ""
var pilot_avatar := "res://assets/pilots/Pilot_EFSF_0079_Common_1.png"
var pilot_name := "驾驶员"
const CAMERA_MODES := ["fixed", "edge", "full"]
var settings := {"master": 1.0, "music": 0.25, "sfx": 1.0, "footsteps": 1.0, "propulsion": 1.0,
	"graphicsQuality": "auto", "cameraFollow": "edge", "mobileAutoLock": false, "gamepadAutoLock": false, "shadows": true, "particles": true, "rotationLock": false,
	"performanceStats": false, "debug": false, "limitWorldPixels": false, "language": "zh", "touch": "auto", "fps": 60,
	"keyBindings": {}, "gamepadBindings": {}, "touchLayout": {}}

var client_translations: Array[Translation] = []

func _exit_tree() -> void:
	# Detach scripted resources before the script runtime shuts down.
	for translation in client_translations:
		TranslationServer.remove_translation(translation)

func _ready() -> void:
	gm = JSON.parse_string(FileAccess.get_file_as_string("res://data/gm.json"))
	city = JSON.parse_string(FileAccess.get_file_as_string("res://data/new_city.json"))
	var terms: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/translations.json"))
	terms.append_array(JSON.parse_string(FileAccess.get_file_as_string("res://data/client_translations.json")))
	for language in ["en", "ja"]:
		var translation := preload("res://scripts/ui/client_translation.gd").new()
		translation.configure(language, terms)
		client_translations.append(translation)
		TranslationServer.add_translation(translation)
	reset_formation()
	load_profile()
	if FileAccess.file_exists("user://settings.json"):
		var saved = JSON.parse_string(FileAccess.get_file_as_string("user://settings.json"))
		if saved is Dictionary:
			for key in settings:
				if saved.has(key): settings[key] = saved[key]

	if settings.cameraFollow not in CAMERA_MODES: settings.cameraFollow = "edge"
	TranslationServer.set_locale(str(settings.language))

const Technology = preload("res://scripts/core/technology.gd")
var technology: Dictionary = Technology.normalize({})
var hangar_units: Array = []
const TEST_HANGAR_CAPACITY := 50
var hangar_capacity := TEST_HANGAR_CAPACITY
var profile_kind := "test"
var test_roster_ids := {}
var hangar_emptied_by_sale := false
var unit_experience: Dictionary = {}
# Editor playtests get all kits and slots without changing saved experience.
var editor_full_mastery := OS.has_feature("editor")
var contact_trust: Dictionary = {"EFSF":0,"ZEON":0,"AEUG":0}
var task_states: Dictionary = {}
var task_progress: Dictionary = {}
var task_progress_save_queued := false
const TaskCatalog = preload("res://scripts/core/task_catalog.gd")
func trust_level(faction: String) -> int:
	var points := int(contact_trust.get(faction,0))
	return 3 if points >= 3000 else 2 if points >= 1500 else 1
func trust_progress(faction: String) -> Dictionary:
	var points := int(contact_trust.get(faction,0))
	var level := trust_level(faction)
	var floor_value := 3000 if level == 3 else 1500 if level == 2 else 0
	var next_value := 3000 if level == 2 else 1500
	return {"level":level,"current":points-floor_value,"required":next_value-floor_value,"fraction":1.0 if level == 3 else float(points-floor_value)/float(next_value-floor_value)}
func award_contact_trust(faction: String, amount: int) -> bool:
	if faction not in ["EFSF","ZEON","AEUG"] or amount <= 0: return false
	var previous := int(contact_trust.get(faction,0))
	contact_trust[faction] = previous + amount
	if save_profile(): return true
	contact_trust[faction] = previous
	return false
func task_requirements_met(task: Dictionary) -> bool:
	if trust_level(str(task.get("faction","EFSF"))) < int(task.get("trust_level",1)): return false
	for prerequisite in task.get("requires",[]):
		if str(task_states.get(str(prerequisite),"")) != "completed": return false
	return true
func task_state(id: String) -> String:
	if task_states.has(id): return str(task_states[id])
	var task := TaskCatalog.by_id(id)
	return "available" if not task.is_empty() and task_requirements_met(task) else "locked"
func task_ready(id: String) -> bool:
	var task := TaskCatalog.by_id(id)
	if task.is_empty() or task_state(id) != "accepted": return false
	for i in range(task.get("objectives",[]).size()):
		if task_objective_progress(id,i) < int(task.objectives[i].get("amount",1)): return false
	return true
func accept_task(id: String) -> bool:
	var task := TaskCatalog.by_id(id)
	if task.is_empty() or task_state(id) != "available": return false
	return _claim_task_rewards(task,task.get("accept_rewards",[]),"accepted")
func record_task_progress(id: String, objective_index: int, amount: int = 1) -> void:
	if task_state(id) != "accepted" or amount <= 0: return
	var progress: Dictionary = task_progress.get(id,{})
	progress[str(objective_index)] = int(progress.get(str(objective_index),0)) + amount
	task_progress[id]=progress
	save_profile()
func task_objective_progress(id: String, index: int) -> int:
	var task := TaskCatalog.by_id(id)
	if index < 0 or index >= task.get("objectives",[]).size(): return 0
	var objective: Dictionary = task.objectives[index]
	if str(objective.get("kind","")) != "progression": return int(task_progress.get(id,{}).get(str(index),0))
	ensure_hangar()
	var selector := str(objective.get("target","any"))
	var value := str(objective.get("target_value",""))
	if str(objective.get("metric","own")) == "own":
		var count := 0
		for unit in hangar_units:
			if task_matches_unit(selector,value,str(unit.get("unit","")),loadout_cost(unit)): count += 1
		return count
	var level := 0
	for unit in hangar_units:
		var unit_id := str(unit.get("unit",""))
		if task_matches_unit(selector,value,unit_id,loadout_cost(unit)): level = maxi(level,mastery_level(unit_id))
	return level
func task_matches_unit(selector: String, value: String, unit_id: String, actual_cost: int = -1) -> bool:
	if selector == "any": return true
	if not Catalog.index.has(unit_id): return false
	var entry: Dictionary = Catalog.index[unit_id]
	var cost := actual_cost if actual_cost >= 0 else int(entry.get("cost",0))
	match selector:
		"unit": return unit_id == value
		"cost": return cost == int(value)
		"cost_min": return cost >= int(value)
		"cost_max": return cost <= int(value)
		"role": return str(entry.get("role","")) == value
	return false
func _queue_task_progress_save() -> void:
	if task_progress_save_queued: return
	task_progress_save_queued = true
	get_tree().create_timer(1.0).timeout.connect(func():
		task_progress_save_queued = false
		save_profile())
func record_task_event(event: Dictionary) -> void:
	if task_states.is_empty(): return
	var changed := false
	for task in TaskCatalog.all():
		var id := str(task.get("id",""))
		if task_state(id) != "accepted": continue
		if not task.get("modes",[]).is_empty() and not str(event.get("mode","") ) in task.modes: continue
		if not task.get("submodes",[]).is_empty() and not str(event.get("submode","") ) in task.submodes: continue
		if not task.get("factions",[]).is_empty() and not str(event.get("faction","") ) in task.factions: continue
		if not task.get("eras",[]).is_empty() and not str(event.get("era","") ) in task.eras: continue
		var progress: Dictionary = task_progress.get(id,{})
		var task_changed := false
		for i in range(task.get("objectives",[]).size()):
			var objective: Dictionary = task.objectives[i]
			if str(objective.get("kind","")) != str(event.get("kind","")): continue
			if not task_matches_unit(str(objective.get("player_unit","any")),str(objective.get("player_value","")),str(event.get("player_unit","")),int(event.get("player_cost",-1))): continue
			if str(objective.get("kind","")) == "kill":
				if str(objective.get("metric","kills")) != str(event.get("metric","kills")) and not (str(objective.get("metric","")) == "kills_assists" and str(event.get("metric","")) == "kills"): continue
				if str(objective.get("weapon","any")) != "any" and str(objective.get("weapon","")) != str(event.get("weapon","")): continue
				if str(objective.get("target","any")) == "building":
					if str(event.get("building","")) != str(objective.get("target_value","main_base")): continue
				elif not str(event.get("building","")).is_empty() or not task_matches_unit(str(objective.get("target","any")),str(objective.get("target_value","")),str(event.get("target_unit","")),int(event.get("target_cost",-1))): continue
			elif str(objective.get("metric","")) != str(event.get("metric","")): continue
			progress[str(i)] = int(progress.get(str(i),0)) + maxi(1,int(event.get("amount",1)))
			task_changed = true
		if task_changed: task_progress[id] = progress;changed = true
	if changed: _queue_task_progress_save()
func complete_task(id: String) -> bool:
	if not task_ready(id): return false
	var task := TaskCatalog.by_id(id)
	return _claim_task_rewards(task,task.get("rewards",[]),"completed")

func _claim_task_rewards(task: Dictionary, rewards: Array, next_state: String) -> bool:
	# Never mark an unresolvable unit reward as claimed.
	for reward in rewards:
		if reward.get("kind") in ["unit_stock","unit_unlock"] and not Catalog.index.has(str(reward.get("id",""))):
			save_error = tr("单位不存在") + " " + str(reward.get("id",""))
			return false
	var previous_technology := technology.duplicate(true)
	var previous_units := hangar_units.duplicate(true)
	var previous_capacity := hangar_capacity
	var previous_empty_flag := hangar_emptied_by_sale
	var previous_states := task_states.duplicate(true)
	_grant_task_rewards(task,rewards)
	task_states[str(task.id)] = next_state
	if save_profile():
		if not rewards.is_empty(): task_rewards_granted.emit()
		return true
	technology = previous_technology
	hangar_units = previous_units
	hangar_capacity = previous_capacity
	hangar_emptied_by_sale = previous_empty_flag
	task_states = previous_states
	return false
func _grant_task_rewards(task: Dictionary,rewards: Array) -> void:
	for reward in rewards:
		var amount := maxi(0,int(reward.get("amount",1)))
		match str(reward.get("kind","")):
			"credits", "materials": technology.resources[str(reward.kind)] = int(technology.resources.get(str(reward.kind),0)) + amount
			"hangar_capacity": hangar_capacity += amount
			"technology_points": technology.points[str(reward.get("faction",task.get("faction","EFSF")))] = int(technology.points.get(str(reward.get("faction",task.get("faction","EFSF"))),0)) + amount
			"unit_stock":
				if amount <= 0: continue
				ensure_hangar()
				hangar_capacity = maxi(hangar_capacity,hangar_units.size()+amount)
				for i in range(amount): hangar_units.append(default_config(str(reward.id)))
				hangar_emptied_by_sale = false
			"unit_unlock":
				var unlocked: Array = technology.get("unlocked_units",[])
				if str(reward.get("id","")) not in unlocked: unlocked.append(str(reward.get("id","")))
				technology.unlocked_units = unlocked
			"technology_flag":
				var flags: Array = technology.get("task_flags",[])
				if str(reward.get("id","")) not in flags: flags.append(str(reward.get("id","")))
				technology.task_flags = flags
				var missions: Array = technology.get("completed_missions",[])
				if str(reward.get("id","")) not in missions: missions.append(str(reward.get("id","")))
				technology.completed_missions = missions
			"part":
				var parts: Dictionary = technology.get("parts",{})
				parts[str(reward.get("id",""))] = int(parts.get(str(reward.get("id","")),0)) + amount
				technology.parts = parts
const MASTERY_THRESHOLDS := [0, 1000, 2000, 4000, 8000]

func mastery_experience(id: String) -> int:
	if editor_full_mastery and Catalog.index.has(id): return MASTERY_THRESHOLDS.back()
	return maxi(0, int(unit_experience.get(id, 0)))

func mastery_level(id: String) -> int:
	var points := mastery_experience(id)
	var level := 1
	for threshold in MASTERY_THRESHOLDS.slice(1):
		if points < int(threshold): break
		level += 1
	return level

func mastery_progress(id: String) -> Dictionary:
	var level := mastery_level(id)
	var points := mastery_experience(id)
	if level >= 5: return {"level": 5, "current": points, "required": MASTERY_THRESHOLDS.back(), "fraction": 1.0}
	var start: int = MASTERY_THRESHOLDS[level - 1]
	var target: int = MASTERY_THRESHOLDS[level]
	return {"level": level, "current": points, "required": target, "fraction": float(points - start) / float(target - start)}

func part_slot_unlocked(id: String, slot_index: int) -> bool:
	return slot_index < 2 or mastery_level(id) >= slot_index + 1

func participation_units(slots: Array, rules: Dictionary, team: int) -> Array[String]:
	var ids: Array[String] = []
	if rules.get("training", false): return ids
	for entry in formation_eligibility(slots, rules, team).available:
		ids.append(str(slots[entry.index].unit))
	return ids

func award_participation(ids: Array[String], team: int, winner: int) -> Dictionary:
	return settle_match(ids, team, winner, 0).awards

# XP and credits belong to the same match and must survive or roll back together.
func settle_match(ids: Array[String], team: int, winner: int, credits: int) -> Dictionary:
	var awards := {}
	if winner in [0, 1] and team in [0, 1]:
		for id in ids:
			if Catalog.index.has(id):
				awards[id] = int(awards.get(id, 0)) + (1000 if winner == team else 500)
	if awards.is_empty() and credits <= 0: return {"saved": true, "awards": {}}
	var previous := unit_experience.duplicate()
	var funds := int(technology.resources.get("credits", 0))
	for id in awards:
		unit_experience[id] = int(unit_experience.get(id, 0)) + awards[id]
	technology.resources.credits = funds + maxi(credits, 0)
	if save_profile(): return {"saved": true, "awards": awards}
	unit_experience = previous
	technology.resources.credits = funds
	return {"saved": false, "awards": {}}

func set_unit_experience(id: String, amount: int) -> bool:
	if not Catalog.index.has(id): return false
	var previous := unit_experience.duplicate(true)
	unit_experience[id] = maxi(0, amount)
	if save_profile(): return true
	unit_experience = previous
	return false

func default_kit_id(id: String) -> String:
	var entry: Dictionary = Catalog.index.get(id, {})
	var kits: Array = entry.get("kits", [])
	if kits.is_empty(): return ""
	return str(entry.get("defaultKit", kits[0].id))

func unit_purchase_price(id: String) -> int:
	var entry: Dictionary = Catalog.index.get(id, {})
	return maxi(0, int(entry.get("purchasePrice", entry.get("price", 0))))

func purchase_blocker(id: String, faction: String) -> String:
	var entry: Dictionary = Catalog.index.get(id, {})
	if entry.is_empty() or entry.get("wip", false) or faction not in ["EFSF", "ZEON"] or faction not in entry.tags:
		return "单位未上架"
	if id not in technology.unlocked_units:
		for project in Technology.data().projects:
			if project.faction == faction and id in project.units: return tr("需要研发") + " · " + tr(str(project.name))
		return "尚未解锁"
	var credits := unit_purchase_price(id)
	var materials := maxi(0, int(entry.get("purchaseMaterials", 0)))
	if credits + materials == 0: return "价格未设定"
	if hangar_units.size() >= hangar_capacity: return "格纳库已满"
	if technology.resources.credits < credits: return "资金不足"
	if technology.resources.materials < materials: return "物资不足"
	return ""

func purchase_unit(id: String, faction: String) -> Dictionary:
	ensure_hangar()
	var reason := purchase_blocker(id, faction)
	if not reason.is_empty(): return {"ok": false, "message": reason}
	var previous: Dictionary = technology.resources.duplicate()
	var emptied := hangar_emptied_by_sale
	technology.resources.credits -= unit_purchase_price(id)
	technology.resources.materials -= maxi(0, int(Catalog.index[id].get("purchaseMaterials", 0)))
	hangar_units.append(default_config(id))
	hangar_emptied_by_sale = false
	if save_profile(): return {"ok": true, "unit": id}
	hangar_units.pop_back()
	hangar_emptied_by_sale = emptied
	technology.resources = previous
	return {"ok": false, "message": save_error}

func sell_hangar_unit(index: int) -> Dictionary:
	ensure_hangar()
	if index < 0 or index >= hangar_units.size(): return {"ok": false, "message": "单位不存在"}
	var previous_units := hangar_units.duplicate(true)
	var previous_empty_flag := hangar_emptied_by_sale
	var previous_formation := formation.duplicate(true)
	var previous_presets := formation_presets.duplicate(true)
	var previous_technology := technology.duplicate(true)
	var id := str(hangar_units[index].unit)
	var proceeds := unit_purchase_price(id) / 4
	hangar_units.remove_at(index)
	if hangar_units.is_empty(): hangar_emptied_by_sale = true
	for collection in [formation] + formation_presets.map(func(preset): return preset.slots):
		for slot in collection:
			if not slot is Dictionary or not slot.get("enabled", false): continue
			var linked := int(slot.get("hangar_index", -1))
			if linked == index:
				slot.enabled = false
				slot.erase("hangar_index")
			elif linked > index:
				slot.hangar_index = linked - 1
			elif linked < 0 and str(slot.get("unit", "")) == id and not hangar_units.any(func(item): return str(item.unit) == id):
				slot.enabled = false
	technology.resources.credits = int(technology.resources.get("credits", 0)) + proceeds
	if save_profile():
		if not room.is_empty(): room.ready = false
		return {"ok": true, "credits": proceeds, "unit": id}
	hangar_units = previous_units
	hangar_emptied_by_sale = previous_empty_flag
	formation = previous_formation
	formation_presets = previous_presets
	technology = previous_technology
	return {"ok": false, "message": save_error}

func develop_technology(id: String) -> Dictionary:
	var previous := technology.duplicate(true)
	var previous_empty_flag := hangar_emptied_by_sale
	ensure_hangar()
	var result := Technology.develop(technology, id, hangar_units)
	if not result.ok: return result
	ensure_hangar()
	var inventory := hangar_units.duplicate(true)
	for unit in result.unlocked:
		if Catalog.index.has(unit) and not Catalog.index[unit].get("wip", false) and not hangar_units.any(func(item): return item.unit == unit): hangar_units.append(default_config(unit)); hangar_emptied_by_sale = false
	if not save_profile():
		technology = previous; hangar_units = inventory; hangar_emptied_by_sale = previous_empty_flag
		return {"ok": false, "message": save_error}
	return result
func award_technology_points(faction: String, amount: int) -> bool:
	if not Technology.data().factions.has(faction) or amount <= 0: return false
	var previous := technology.duplicate(true)
	technology.points[faction] = int(technology.points.get(faction, 0)) + amount
	if save_profile(): return true
	technology = previous; return false


func ensure_hangar() -> void:
	if profile_kind != "test" or hangar_emptied_by_sale or not hangar_units.is_empty(): return
	test_roster_ids.clear()
	_complete_test_roster()

# Append new releases without changing hangar indices or regranting sold units on reload.
func _complete_test_roster() -> void:
	var owned := {}
	for item in hangar_units: owned[item.unit] = true
	for entry in Catalog.entries:
		if entry.get("wip", false) or test_roster_ids.has(entry.id): continue
		test_roster_ids[entry.id] = true
		if not owned.has(entry.id): hangar_units.append(default_config(str(entry.id)))
	if not hangar_units.is_empty(): hangar_emptied_by_sale = false
	hangar_capacity = maxi(TEST_HANGAR_CAPACITY, inventory_capacity())

func hangar_number(config: Dictionary) -> int:
	ensure_hangar()
	var index := int(config.get("hangar_index", -1))
	if index >= 0 and index < hangar_units.size() and hangar_units[index].unit == config.unit: return index + 1
	for i in range(hangar_units.size()):
		if hangar_units[i].unit == config.unit and hangar_units[i].kit == config.kit: return i + 1
	for i in range(hangar_units.size()):
		if hangar_units[i].unit == config.unit: return i + 1
	return 0
func inventory_capacity() -> int:
	return maxi(hangar_capacity, hangar_units.size())

func add_hangar_unit(id: String) -> void:
	ensure_hangar()
	if Catalog.index.has(id):
		if hangar_units.size() >= hangar_capacity: hangar_capacity = inventory_capacity() + 10
		hangar_units.append(default_config(id))
		hangar_emptied_by_sale = false
		save_profile()

func default_config(unit: String = "RGM_79", kit: String = "") -> Dictionary:
	if not Catalog.index.has(unit): unit = "RGM_79"
	if kit.is_empty(): kit = default_kit_id(unit)
	return {"enabled": true, "unit": unit, "kit": kit, "shield": true, "primary": 0, "module": 0}

func reset_formation() -> void:
	formation = [default_config("RGM_79T"), default_config("RGM_79"), default_config("RGM_79"), default_config("RGC_80")]

func _initial_presets() -> void:
	reset_formation()
	var zeon := [default_config("MS_06T"), default_config("MS_06F2"), default_config("MS_06F"), default_config("MS_07B")]
	for slots in [formation, zeon]:
		var allocated := {}
		for config in slots:
			var index := -1
			for i in hangar_units.size():
				if not allocated.has(i) and hangar_units[i].unit == config.unit and hangar_units[i].kit == config.kit:
					index = i
					break
			if index < 0:
				index = hangar_units.size()
				hangar_units.append(config.duplicate(true))
			config.hangar_index = index
			allocated[index] = true
	hangar_capacity = inventory_capacity()
	active_formation = "default"
	formation_presets = [
		{"id": active_formation, "name": "地球联邦军", "slots": formation.duplicate(true)},
		{"id": "zeon", "name": "吉翁公国军", "slots": zeon},
	]

func load_profile() -> void:
	if not FileAccess.file_exists(save_path):
		profile_kind = "test"
		hangar_capacity = TEST_HANGAR_CAPACITY
		ensure_hangar()
		_initial_presets()
		return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not parsed is Dictionary or not parsed.get("formation") is Array: return
	technology = Technology.normalize(parsed.get("technology", {}))
	hangar_capacity = maxi(30, int(parsed.get("hangar_capacity", 30)))
	hangar_units.clear()
	hangar_emptied_by_sale = bool(parsed.get("hangar_emptied_by_sale", false))
	unit_experience.clear()
	contact_trust = parsed.get("contact_trust",contact_trust)
	task_states = parsed.get("task_states",{})
	task_progress = parsed.get("task_progress",{})
	for id in parsed.get("unit_experience", {}):
		if Catalog.index.has(str(id)): unit_experience[str(id)] = maxi(0, int(parsed.unit_experience[id]))
	for item in parsed.get("hangar_units", []):
		if item is Dictionary and Catalog.index.has(str(item.get("unit", ""))): hangar_units.append(item.duplicate(true))
	profile_kind = str(parsed.get("profile_kind", "test"))
	test_roster_ids.clear()
	if profile_kind == "test":
		if parsed.get("test_roster_ids") is Array:
			for id in parsed.test_roster_ids: test_roster_ids[str(id)] = true
		_complete_test_roster()
	pilot_avatar = str(parsed.get("pilot_avatar", pilot_avatar))
	pilot_name = str(parsed.get("pilot_name", "驾驶员")).left(24)
	for index in range(mini(4, parsed.formation.size())):
		var item = parsed.formation[index]
		if item is Dictionary:
			var config := default_config(str(item.get("unit", "RGM_79")), str(item.get("kit", "")))
			config.enabled = item.get("enabled", true) == true
			if item.has("hangar_index"): config.hangar_index = int(item.hangar_index)
			if item.has("paint_scheme"): config.paint_scheme = str(item.paint_scheme)
			config.shield = item.get("shield", true) == true
			if item.has("shield_id"): config.shield_id = str(item.shield_id)
			for key in ["main_slots", "secondary_slots"]:
				if item.get(key) is Array: config[key] = item[key].map(func(value): return int(value))
			formation[index] = config

	formation_presets.clear()
	for preset in parsed.get("formation_presets", []):
		if not preset is Dictionary or not preset.get("slots") is Array or preset.slots.size() != 4: continue
		if not preset.slots.all(func(slot): return slot is Dictionary and Catalog.index.has(str(slot.get("unit", "")))): continue
		formation_presets.append({"id": str(preset.get("id", "")), "name": str(preset.get("name", "编组")).left(40), "slots": preset.slots.duplicate(true)})
	active_formation = str(parsed.get("active_formation", "default"))
	if not formation_presets.any(func(preset): return preset.id == active_formation): formation_presets.clear(); active_formation = "default"

	# Training chassis now have a single fixed kit, including old saved presets.
	for roster in [hangar_units,formation] + formation_presets.map(func(preset):return preset.slots):
		for slot in roster:
			if slot is Dictionary and slot.get("unit","") in ["RGM_79T","MS_06T"]:
				slot.kit = default_kit_id(slot.unit)
				slot.erase("main_slots")
				slot.erase("secondary_slots")
	_sync_hangar_paint()

func _sync_hangar_paint() -> void:
	if hangar_units.is_empty(): return
	for collection in [formation] + formation_presets.map(func(preset): return preset.slots):
		for item in collection:
			if not item is Dictionary or not item.get("enabled",false): continue
			# Older and starter formations only have a model and kit.
			var index := hangar_number(item) - 1
			if index < 0: continue
			item.hangar_index = index
			if hangar_units[index].has("paint_scheme"):
				item.paint_scheme = hangar_units[index].paint_scheme

func remember_formation() -> void:
	if formation_presets.is_empty(): formation_presets.append({"id": "default", "name": "编组 1", "slots": formation.duplicate(true)})
	for preset in formation_presets:
		if preset.id == active_formation: preset.slots = formation.duplicate(true)

func select_formation(id: String) -> bool:
	remember_formation()
	for preset in formation_presets:
		if preset.id != id: continue
		active_formation = id; formation = preset.slots.duplicate(true)
		if not room.is_empty(): room.ready = false
		save_profile(); return true
	return false

func add_formation(title: String) -> String:
	remember_formation()
	var id := "formation_" + str(Time.get_ticks_usec())
	var slots: Array = []
	for i in range(4):
		var config := default_config(); config.enabled = false; slots.append(config)
	formation_presets.append({"id": id, "name": title.strip_edges().left(40), "slots": slots})
	select_formation(id); return id

func set_hangar_paint_scheme(index: int, scheme: String) -> bool:
	if index < 0 or index >= hangar_units.size():
		return false
	var unit := str(hangar_units[index].unit)
	if scheme != "none" and PaintRules.scheme_path(unit, scheme).is_empty():
		return false
	var previous_units := hangar_units.duplicate(true)
	var previous_formation := formation.duplicate(true)
	var previous_presets := formation_presets.duplicate(true)
	hangar_units[index].paint_scheme = scheme
	_sync_hangar_paint()
	if save_profile():
		if LobbyClient.state == "connected":
			LobbyClient.update_formation()
		return true
	hangar_units = previous_units
	formation = previous_formation
	formation_presets = previous_presets
	return false

func clear_saved_paint_scheme(unit: String, scheme: String) -> bool:
	var previous_units := hangar_units.duplicate(true)
	var previous_formation := formation.duplicate(true)
	var previous_presets := formation_presets.duplicate(true)
	for item in hangar_units:
		if str(item.get("unit", "")) == unit and str(item.get("paint_scheme", "default")) == scheme:
			item.paint_scheme = "none"
	for collection in [formation] + formation_presets.map(func(preset): return preset.slots):
		for slot_config in collection:
			if str(slot_config.get("unit", "")) == unit and str(slot_config.get("paint_scheme", "default")) == scheme:
				slot_config.paint_scheme = "none"
	if save_profile():
		if LobbyClient.state == "connected":
			LobbyClient.update_formation()
		return true
	hangar_units = previous_units
	formation = previous_formation
	formation_presets = previous_presets
	return false

func save_profile() -> bool:
	remember_formation()
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		save_error = "保存失败：" + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({"version": 4, "profile_kind": profile_kind, "test_roster_ids": test_roster_ids.keys(), "technology": technology, "hangar_capacity": hangar_capacity, "hangar_units": hangar_units, "hangar_emptied_by_sale": hangar_emptied_by_sale, "unit_experience": unit_experience, "contact_trust": contact_trust, "task_states": task_states, "task_progress": task_progress, "pilot_name": pilot_name, "pilot_avatar": pilot_avatar, "formation": formation, "formation_presets": formation_presets, "active_formation": active_formation}, "\t"))
	save_error = "" if file.get_error() == OK else "保存失败，请检查存储空间"
	return save_error.is_empty()

func set_setting(key: String, value) -> void:
	if not settings.has(key): return
	settings[key] = value
	if key == "language": TranslationServer.set_locale(str(value))
	var file := FileAccess.open("user://settings.json", FileAccess.WRITE)
	if file: file.store_string(JSON.stringify(settings, "\t"))
	settings_changed.emit()

func weapon(id: String) -> Dictionary:
	for item in gm.weapons:
		if item.id == id: return item
	return {}

func effective_loadout(config: Dictionary) -> Dictionary:
	var effective := config
	var id := str(config.get("unit", ""))
	if mastery_level(id) < 2 and Catalog.index.has(id):
		var default_kit := default_kit_id(id)
		if not default_kit.is_empty() and str(config.get("kit", default_kit)) != default_kit:
			effective = config.duplicate(true)
			effective.kit = default_kit
	return effective

func submitted_formation() -> Array:
	return formation.map(effective_loadout)

func model(config: Dictionary) -> Dictionary:
	# A battle roster already contains the kits selected by their owners.
	# Applying this machine's XP again can change the weapon indices on the wire.
	if is_instance_valid(LobbyClient) and not LobbyClient.battle.is_empty():
		return Catalog.model(config)
	return Catalog.model(effective_loadout(config))

func stats(config: Dictionary) -> Dictionary:
	return model_stats(model(config),config)

func model_stats(data:Dictionary,config:Dictionary={}) -> Dictionary:
	var unit: Dictionary = data.unit
	var source: Dictionary = unit.get("sourceStats", {})
	var mobility: Dictionary = unit.get("mobility", {})
	return {"hp": float(unit.stats.hp),
		"speed": preload("res://scripts/core/mobility_units.gd").speed(unit, "move"),
		"boost": preload("res://scripts/core/mobility_units.gd").speed(unit, "boost"),
		"shield": float(unit.get("shield", {}).get("hp", 0)) if config.get("shield", true) else 0.0}

func create_room() -> void:
	room_messages.clear()
	post_room_message(pilot_name + " 加入了房间", true)
	room = {"name": "离线演习室", "map": "NEWCITY_01", "enemies": 18, "team_size": 18,
		"duration": 600, "target": 100, "ready": false, "spawn": 1, "faction": true, "unit_cost_limit": 0, "formation_cost_limit": 0, "capacity": 18, "player_team": 0, "submode": "order", "ai_difficulty": "hard", "fog_of_war": true}
	select_map("NEWCITY_01")

func room_count(team: int) -> int:
	return int(room.get("team_size" if team == 0 else "enemies", 0))
func set_room_count(team: int, count: int) -> void:
	room["team_size" if team == 0 else "enemies"] = clampi(count, 1 if team == int(room.get("player_team", 0)) else 0, int(room.get("capacity", 50)))
	room.ready = false
func initial_strength() -> int:
	return 5000 * maxi(1, maxi(room_count(0), room_count(1)))
func post_room_message(message: String, system: bool = false) -> void:
	var content := message.strip_edges().left(500)
	if content.is_empty(): return
	room_messages.append(("系统: " if system else pilot_name + ": ") + content)
	if room_messages.size() > 200: room_messages.pop_front()
	room_chat_changed.emit()

func can_start() -> bool:
	return not room.is_empty() and room.get("is_host", true) and formation_issues().is_empty()

func team_count() -> int:
	return formation.filter(func(slot): return slot.enabled).size()

func loadout_cost(config: Dictionary) -> int:
	var data: Dictionary = model(config)
	return int(data.cost)

const PERSONAL_SLOTS := 4
const FACTION_SLOTS := 2

func has_faction_units(rules: Dictionary) -> bool:
	return not rules.get("training", false) and rules.get("submode", "order") != "expedition"

# These loans are resolved from team membership, never from the client loadout.
# Each has its own sortie timer, and neither consumes the player's formation budget.
func deployment_roster(slots: Array, rules: Dictionary, team: int, submitted := false) -> Dictionary:
	var result := formation_eligibility(slots, rules, team, submitted)
	result.configs = slots.duplicate()
	if slots.size() != PERSONAL_SLOTS or not has_faction_units(rules): return result
	var config := default_config("RGM_79_E", "kit_0") if team == 0 else default_config("MS_06F", "machine_gun")
	var loan_rules := rules.duplicate()
	loan_rules.formation_cost_limit = 0
	var check: Dictionary = formation_eligibility([config], loan_rules, team, true).entries[0]
	for index in FACTION_SLOTS:
		var entry := check.duplicate(true)
		entry.index = PERSONAL_SLOTS + index
		result.configs.append(config.duplicate())
		result.entries.append(entry)
		if entry.allowed: result.available.append(entry)
	return result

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

func select_map(id: String) -> void:
	var expedition:bool=room.get("submode")=="expedition" and room.has("mission_seed")
	var signature:=str(room.get("mission_seed")) if expedition else ""
	if not expedition and id != "TRAINING" and not OS.has_feature("editor") and not map_catalog.any(func(item):return item.id == id): return
	if expedition and signature==loaded_operation:return
	loaded_operation=signature
	var path := "res://data/maps/" + ("DENSE_FOREST" if expedition else id) + ".json"
	if not FileAccess.file_exists(path): return
	city = JSON.parse_string(FileAccess.get_file_as_string(path))
	if expedition:preload("res://scripts/maps/expedition.gd").generate(city,int(room.mission_seed))
	room["map"] = id
	if not room.get("online", false):
		room.capacity = 5 if room.get("submode")=="expedition" else preload("res://scripts/core/map_rules.gd").team_capacity(id)
		for key in ["team_size", "enemies"]:
			if room.has(key): room[key] = mini(int(room[key]), int(room.capacity))
	room["spawn"] = 1
	MapCache.set_map(city)
