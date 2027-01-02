extends RefCounted
## Imported common motion names may refer to the same track. Resolve on model
## creation, after both the global weapon and the kit's overrides are known.
const Resources = preload("res://scripts/core/unit_resources.gd")
const INDEX := "res://data/library/melee_clips.json"
# The source weapon supplies the matching strike window when choosing a clip
# manually. These templates are available even if no current kit uses them.
const MOTION_WEAPONS := {
	"Common_Kick_A": "GBO2_Common_Kick_A",
	"Common_Kick_A_L": "GBO2_Common_Kick_A_L",
	"Common_Dash_Saber_Sweep": "EF_BeamSaber_Dash_Sweep",
	"Common_Dash_Hawk_Sweep": "ZN_HeatHawk_Dash_Sweep",
}
# These two weapons already have unit-specific mounts indexed by the editor.
# Only borrow their timing, without re-registering duplicate visual layers.
static func motion_weapon(clip: String) -> String:
	match clip:
		"Common_Melee_Thrust_A": return "EF_BeamSaber_Thrust_A"
		"Common_Melee_Dash_A": return "EF_BeamSaber_Dash_A"
	return MOTION_WEAPONS.get(clip,"")

static var clips: Dictionary = _index()

static func _index() -> Dictionary:
	var names: Dictionary = JSON.parse_string(FileAccess.get_file_as_string(INDEX))
	# Also expose the project's own variants that aren't in the GBO2 archive.
	for suffix in ["A_Fast","F_Fast","D","Double_A_Fixed","F_GP_03D","Dagger_R","Dagger_L","Double_DaggerSpin"]:
		var id := "Common_Melee_" + str(suffix)
		names[id] = id
	for id in MOTION_WEAPONS:
		names[id] = id
	names["Common_FastMove"] = "Common_FastMove"
	return names

static func include_clip(model: Dictionary, id: String) -> void:
	if id.is_empty() or model.get("animations", {}).has(id): return
	var name := id.get_slice("__Armory_", 0)
	if not clips.has(name): return
	var file := str(clips[name])
	var local: Dictionary = model.get("animations", {})
	var track: Dictionary = local.get(name, {})
	if track.is_empty():
		track = Resources.resolve({"$resource": Resources.ROOT + "animations/" + file + ".json"})
	# Several kits can share a unit dictionary. Never add preview-only clips to it.
	model.animations = local.duplicate()
	model.animations[id] = track

static func bind(model: Dictionary) -> void:
	for weapon in model.weapons:
		if weapon.get("combos", []).is_empty(): continue
		for stage in weapon.combos:
			include_clip(model, str(stage.get("clip", weapon.get("clip", ""))))
		include_clip(model, str(weapon.get("clashFinish", {}).get("clip", "")))
		include_clip(model, str(weapon.get("counter", {}).get("stage", {}).get("clip", "")))
