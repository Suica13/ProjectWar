extends RefCounted
## Resolve only the loadouts that can actually enter this battle. Queue all
## imports together, before the atlas reads back any sheets. The world holds
## references until teardown so lazy load() calls also hit the resource cache.
const Atlas := preload("res://scripts/rendering/unit_texture_atlas.gd")
const COMMON := ["Boost_Start", "Daze_1", "Stagger_1", "Stun_1", "Smoke_1", "Protect_1", "Burned_1",
	"Explosion_Hit_1", "Explosion_Ground_1", "Explosion_Water_1", "Cqb_Hit_1", "Light_75_NotAttached"]

static func prepare(world) -> void:
	var models := {}
	for actor in world.actors:
		models[JSON.stringify(actor.config)] = actor.model
	for formation in world.ai_formations.values():
		_collect(models, formation.slots)
	_collect(models, Session.formation)
	for member in LobbyClient.battle.get("members", []):
		_collect(models, member.get("formation", []))
	var paths := {}
	var parts := {}
	for id in COMMON:
		_effect(paths, id)
	if Session.city.get("environment", "") == "space":
		_effect(paths, "Explosion_Space_1")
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
			for field in ["fireEffect", "hitEffect", "explosionEffect", "chargeEffect", "chargeFullEffect", "chargeReadyEffect"]:
				if weapon.has(field): _effect(paths, weapon[field])
			for id in weapon.get("muzzleEffects", []):
				_effect(paths, id)
			var damage: Dictionary = weapon.get("damageComponents", {})
			if float(damage.get("meleeBeam", 0)) <= 0 and float(damage.get("beam", 0)) <= 0:
				for stage in weapon.get("combos", []):
					for id in stage.get("swingEffects", []): _effect(paths, id)
	var transition: Dictionary = world.player.model.presentation.get("deathTransition", {})
	paths[transition.get("texture", "")] = true
	var cracks: Array = transition.get("crackTextures", [])
	if not cracks.is_empty():
		var path := str(cracks[world.player.actor_id % cracks.size()])
		paths[path if path.begins_with("res://") else "res://assets/" + path] = true
	parts.erase("")
	paths.merge(parts)
	var pending := PackedStringArray()
	for file in paths:
		if not file or Atlas.regions.has(file) or not ResourceLoader.exists(file): continue
		if ResourceLoader.load_threaded_request(file, "Texture2D") == OK:
			pending.append(file)
	for file in pending:
		var sheet := ResourceLoader.load_threaded_get(file) as Texture2D
		if sheet: world.textures[file] = sheet
	Atlas.prepare(world.actors, parts)
	for file in parts:
		if Atlas.regions.has(file): world.textures.erase(file)

static func _collect(models: Dictionary, slots: Array) -> void:
	for config in slots:
		if not config.is_empty() and config.get("enabled", true):
			var key := JSON.stringify(config)
			if not models.has(key): models[key] = Session.model(config)

static func _effect(paths: Dictionary, id: String) -> void:
	if Catalog.effects.has(id):
		paths[Catalog.effects[id].get("texture", "")] = true
