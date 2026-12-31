extends RefCounted
## Resolve only the loadouts that can actually enter this battle. Queue all
## imports together, before the atlas reads back any sheets. The world holds
## references until teardown so lazy load() calls also hit the resource cache.
const BeamBatch := preload("res://scripts/components/beam_batch.gd")
const Atlas := preload("res://scripts/rendering/unit_texture_atlas.gd")
const COMMON := ["Boost_Start", "Smoke_1", "Protect_1", "Burned_1",
	"Explosion_Hit_1", "Light_75_NotAttached"]

# Only expand configurations that can be reached from the current roster.
# Form changes must not mutate live actor configs or consume an AI selection.
static func _alternates(models: Dictionary, configs: Dictionary, space: bool) -> void:
	var pending := configs.keys()
	while not pending.is_empty():
		var key: String = pending.pop_back()
		var config: Dictionary = configs[key]
		var model: Dictionary = models[key]
		for skill in model.unit.get("abilities", []):
			var kind: String = skill.get("type", "")
			var next: Dictionary
			if kind == "transform" or (kind == "flight" and space and model.get("flight_armament", false)):
				if config.get("transformed", false): continue
				next = config.duplicate()
				next.transformed = true
				if kind == "flight": next.flight_weapons = true
			elif kind in ["armor_purge", "ejection"] and skill.get("permanent", false):
				if config.has("authored_form") and not (kind == "ejection" and config.authored_form == "armor_purge"): continue
				next = config.duplicate()
				next.authored_form = skill.id
			else:
				continue
			var id := JSON.stringify(next)
			if models.has(id): continue
			configs[id] = next
			models[id] = Session.model(next)
			pending.append(id)

static func prepare(world) -> void:
	var extended := "--defer-battle-warmup" not in OS.get_cmdline_user_args()
	var models := {}
	var configs := {}
	for actor in world.actors:
		var key := JSON.stringify(actor.config)
		models[key] = actor.model
		configs[key] = actor.config
	for formation in world.ai_formations.values():
		_collect(models, configs, formation.slots)
	_collect(models, configs, Session.formation)
	for member in LobbyClient.battle.get("members", []):
		_collect(models, configs, member.get("formation", []))
	if extended:
		if Session.has_faction_units(Session.room):
			for team in 2:
				var roster := Session.deployment_roster(Session.formation, Session.room, team)
				_collect(models, configs, roster.configs.slice(Session.PERSONAL_SLOTS))
		_alternates(models, configs, world.player.in_space)
		var pilot := Catalog.model({"unit":"Pilot"})
		models["Pilot"] = pilot
	var effects := {}
	var projectiles := {}
	var paths := {}
	var parts := {}
	for id in COMMON:
		_effect(paths, effects, id)
	for model in models.values():
		var textures: Dictionary = model.unit.materials.textures
		for layer in model.unit.layers:
			if layer.get("hidden", false) or "Boost" in str(layer.name): continue
			parts[textures.get(layer.texture, "")] = true
			var mount: Dictionary = layer.get("weaponVisual", {})
			for mode in ["held", "holstered"]:
				if mount.has(mode):
					parts[textures.get(mount[mode].get("texture", ""), "")] = true
		for weapon in model.weapons:
			# Feed rows are created synchronously by the damage callback.
			var icon := str(weapon.get("icon", ""))
			if icon.begins_with("res://assets/") and icon.get_extension().to_lower() in ["png", "webp", "svg"]:
				paths[icon] = true
			for key in weapon.get("attackTextures", {}).values():
				parts[textures.get(key, "")] = true
			var shot: Dictionary = weapon.get("projectile", {})
			paths[shot.get("texture", "")] = true
			paths[shot.get("trail", {}).get("texture", "")] = true
			if extended and not shot.is_empty():
				# Match projectile_system.fire: runtime styles may replace the
				# authored image or remove the trail entirely.
				if weapon.has("visualFx"): shot = BeamBatch.prepare_shot(weapon).projectile
				projectiles[shot.get("texture", "")] = true
				projectiles[shot.get("trail", {}).get("texture", "")] = true
			for field in ["fireEffect", "hitEffect", "explosionEffect", "chargeEffect", "chargeFullEffect", "chargeReadyEffect"]:
				if (extended or weapon.get("type") != "melee") and weapon.has(field): _effect(paths, effects, weapon[field])
			for id in weapon.get("muzzleEffects", []):
				_effect(paths, effects, id)
	var transition: Dictionary = world.player.model.presentation.get("deathTransition", {})
	paths[transition.get("texture", "")] = true
	var cracks: Array = transition.get("crackTextures", [])
	if not cracks.is_empty():
		var path := str(cracks[world.player.actor_id % cracks.size()])
		paths[path if path.begins_with("res://") else "res://assets/" + path] = true
	parts.erase("")
	projectiles.erase("")
	paths.merge(projectiles)
	paths.merge(parts)
	var pending := PackedStringArray()
	for file in paths:
		if not file or Atlas.regions.has(file) or not ResourceLoader.exists(file): continue
		if ResourceLoader.load_threaded_request(file, "Texture2D") == OK:
			pending.append(file)
	for file in pending:
		var sheet := ResourceLoader.load_threaded_get(file) as Texture2D
		if sheet: world.textures[file] = sheet
	if extended:
		for file in projectiles:
			if world.textures.has(file): world.projectile_system.texture(file)
		for id in effects:
			var sheet: Texture2D = world.textures.get(effects[id])
			if sheet != null: world.combat_fx.prepare_sheet(id, sheet)
	Atlas.prepare(world.actors, parts)
	for file in parts:
		if Atlas.regions.has(file): world.textures.erase(file)

static func _collect(models: Dictionary, configs: Dictionary, slots: Array) -> void:
	for config in slots:
		if not config.is_empty() and config.get("enabled", true):
			var key := JSON.stringify(config)
			if not models.has(key):
				configs[key] = config
				models[key] = Session.model(config)

static func _effect(paths: Dictionary, effects: Dictionary, id: String) -> void:
	if Catalog.effects.has(id):
		var path: String = Catalog.effects[id].get("texture", "")
		effects[id] = path
		paths[path] = true
