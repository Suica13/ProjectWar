extends Node
signal settings_changed
signal room_chat_changed
const Factions = preload("res://scripts/core/faction_rules.gd")
var room_messages: Array[String] = []
const SAVE_PATH := "user://offline_profile_v2.json"
const PRIMARY_IDS := ["EF_BeamSprayGun", "EF_90mmMG", "EF_HypeBazooka"]
const MODULE_NAMES := ["原版配置"]
var save_path := SAVE_PATH
var gm: Dictionary
var map_catalog: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/maps/catalog.json"))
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
var settings := {"master": 1.0, "music": 0.25, "sfx": 1.0, "footsteps": 1.0, "propulsion": 1.0,
	"graphicsQuality": "auto", "shadows": true, "particles": true, "rotationLock": false,
	"performanceStats": false, "debug": false, "limitWorldPixels": false, "language": "zh", "touch": "auto", "fps": 60}

func _ready() -> void:
	gm = JSON.parse_string(FileAccess.get_file_as_string("res://data/gm.json"))
	city = JSON.parse_string(FileAccess.get_file_as_string("res://data/new_city.json"))
	var terms: Array = JSON.parse_string(FileAccess.get_file_as_string("res://data/translations.json"))
	for language in ["zh", "en", "ja"]:
		var translation := Translation.new(); translation.locale = language
		var column: int = ["zh", "en", "ja"].find(language)
		for row in terms:
			if row is Array and row.size() > column: translation.add_message(str(row[0]), str(row[column]))
		TranslationServer.add_translation(translation)
	reset_formation()
	load_profile()
	if FileAccess.file_exists("user://settings.json"):
		var saved = JSON.parse_string(FileAccess.get_file_as_string("user://settings.json"))
		if saved is Dictionary:
			for key in settings:
				if saved.has(key): settings[key] = saved[key]

	TranslationServer.set_locale(str(settings.language))

const Technology = preload("res://scripts/core/technology.gd")
var technology: Dictionary = Technology.normalize({})
var hangar_units: Array = []
var hangar_capacity := 30
func develop_technology(id: String) -> Dictionary:
	var previous := technology.duplicate(true)
	ensure_hangar()
	var result := Technology.develop(technology, id, hangar_units)
	if not result.ok: return result
	ensure_hangar()
	var inventory := hangar_units.duplicate(true)
	for unit in result.unlocked:
		if Catalog.index.has(unit) and not hangar_units.any(func(item): return item.unit == unit): hangar_units.append(default_config(unit))
	if not save_profile():
		technology = previous; hangar_units = inventory
		return {"ok": false, "message": save_error}
	return result
func award_technology_points(faction: String, amount: int) -> bool:
	if not Technology.data().factions.has(faction) or amount <= 0: return false
	var previous := technology.duplicate(true)
	technology.points[faction] = int(technology.points.get(faction, 0)) + amount
	if save_profile(): return true
	technology = previous; return false


func ensure_hangar() -> void:
	if not hangar_units.is_empty(): return
	for entry in Catalog.entries:
		if not entry.get("wip", false): hangar_units.append(default_config(str(entry.id)))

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
		save_profile()

func default_config(unit: String = "RGM_79", kit: String = "") -> Dictionary:
	if not Catalog.index.has(unit): unit = "RGM_79"
	if kit.is_empty(): kit = str(Catalog.index[unit].get("defaultKit", Catalog.index[unit].kits[0].id))
	return {"enabled": true, "unit": unit, "kit": kit, "shield": true, "primary": 0, "module": 0}

func reset_formation() -> void:
	formation = [default_config("RGM_79"), default_config("RGM_79_G"), default_config("RGM_79"), default_config("RGM_79_G")]

func load_profile() -> void:
	if not FileAccess.file_exists(save_path): return
	var parsed = JSON.parse_string(FileAccess.get_file_as_string(save_path))
	if not parsed is Dictionary or not parsed.get("formation") is Array: return
	technology = Technology.normalize(parsed.get("technology", {}))
	hangar_capacity = maxi(30, int(parsed.get("hangar_capacity", 30)))
	hangar_units.clear()
	for item in parsed.get("hangar_units", []):
		if item is Dictionary and Catalog.index.has(str(item.get("unit", ""))): hangar_units.append(item.duplicate(true))
	pilot_avatar = str(parsed.get("pilot_avatar", pilot_avatar))
	pilot_name = str(parsed.get("pilot_name", "驾驶员")).left(24)
	for index in range(mini(4, parsed.formation.size())):
		var item = parsed.formation[index]
		if item is Dictionary:
			var config := default_config(str(item.get("unit", "RGM_79")), str(item.get("kit", "")))
			config.enabled = item.get("enabled", true) == true
			if item.has("hangar_index"): config.hangar_index = int(item.hangar_index)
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

func save_profile() -> bool:
	remember_formation()
	var file := FileAccess.open(save_path, FileAccess.WRITE)
	if file == null:
		save_error = "保存失败：" + error_string(FileAccess.get_open_error())
		return false
	file.store_string(JSON.stringify({"version": 4, "technology": technology, "hangar_capacity": hangar_capacity, "hangar_units": hangar_units, "pilot_name": pilot_name, "pilot_avatar": pilot_avatar, "formation": formation, "formation_presets": formation_presets, "active_formation": active_formation}, "\t"))
	save_error = "" if file.get_error() == OK else "保存失败，请检查存储空间"
	return save_error.is_empty()

func set_setting(key: String, value) -> void:
	if not settings.has(key): return
	settings[key] = value
	var file := FileAccess.open("user://settings.json", FileAccess.WRITE)
	if file: file.store_string(JSON.stringify(settings, "\t"))
	settings_changed.emit()

func weapon(id: String) -> Dictionary:
	for item in gm.weapons:
		if item.id == id: return item
	return {}

func model(config: Dictionary) -> Dictionary:
	return Catalog.model(config)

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
		"duration": 600, "target": 100, "ready": false, "spawn": 1, "faction": true, "unit_cost_limit": 0, "formation_cost_limit": 0, "capacity": 18, "player_team": 0, "submode": "order", "ai_difficulty": "hard"}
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

func formation_eligibility(slots: Array, rules: Dictionary, team: int) -> Dictionary:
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
				cost = loadout_cost(config)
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

func formation_issues() -> Array:
	var result: Dictionary = formation_eligibility(formation, room, int(room.get("player_team", 0)))
	var issues: Array = []
	if result.available.is_empty() and not formation.any(func(slot): return slot is Dictionary and slot.get("enabled", false)): issues.append("至少编入一台机体")
	for entry in result.entries:
		for reason in entry.reasons:
			if reason == "formation": continue
			issues.append("槽 %d %s" % [int(entry.index) + 1, formation_reason_text(reason, entry)])
	if result.over_budget: issues.append("编组总 COST %d 超出房间上限 %d" % [int(result.total), int(room.get("formation_cost_limit", 0))])
	return issues

func select_map(id: String) -> void:
	var expedition:bool=room.get("submode")=="expedition" and room.has("mission_seed")
	var signature:=str(room.get("mission_seed")) if expedition else ""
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
