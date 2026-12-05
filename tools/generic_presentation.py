from pathlib import Path
p=Path('scripts/gm_visual.gd');s=p.read_text(encoding='utf8');s=s.replace('var clock := 0.0','var clock := 0.0\nvar model: Dictionary = {}\nvar actor\nvar current_pose: Dictionary = {}\nvar state_clip := ""\nvar attack_rate := 1.0')
s=s.replace('func _ready() -> void:\n\tscale', 'func _ready() -> void:\n\tif model.is_empty(): model = Catalog.model({"unit": "RGM_79", "kit": "beam_spray"})\n\tbuild_model()\n\nfunc build_model() -> void:\n\tfor child in get_children():\n\t\tremove_child(child)\n\t\tchild.queue_free()\n\tlayers.clear()\n\tsprites.clear()\n\tscale')
s=s.replace('Session.gm', 'model')
s=s.replace('\t\tif layer.name == "Head_Close" or layer.name == "BoostReversing":\n\t\t\tcontinue\n','')
s=s.replace('\t\tsprite.texture = load(model.unit.materials.textures[layer.texture])','\t\tvar file: String = model.unit.materials.textures.get(layer.texture, "")\n\t\tif file.is_empty(): continue\n\t\tsprite.texture = load(file)\n\t\tsprite.texture_filter = CanvasItem.TEXTURE_FILTER_NEAREST\n\t\tsprite.name = str(layer.name).validate_node_name()')
s=s.replace('var cache_key := clip_name + str(frame)','var cache_key: String = model.unit.id + ":" + model.kit + ":" + clip_name + ":" + str(frame)')
s=s.replace('var clip: Dictionary = model.animations.get(clip_name, {})','var clip: Dictionary = model.unit.get("animationOverrides", {}).get(clip_name, model.animations.get(clip_name, {}))')
s=s.replace('attack_time += delta','attack_time += delta * attack_rate')
s=s.replace('\tif dead:\n\t\tclip = "Common_Dead"','\tif not state_clip.is_empty(): clip = state_clip\n\tif dead:\n\t\tclip = "Common_Dead"')
a=s.index('\t\tvar name_key: String = layer.name');b=s.index('\t\tif not sprite.visible:',a)
s=s[:a]+'\t\tsprite.visible = layer_visible(layer)\n'+s[b:]
s=s.replace('\tfor layer in layers:\n\t\tvar sprite', '\tcurrent_pose = pose\n\tif actor != null and not actor.turret_angles.is_empty():\n\t\tpose = pose.duplicate()\n\t\tfor bone in actor.turret_angles:\n\t\t\tpose[bone] = {"dir": rad_to_deg(actor.turret_angles[bone]) - float(model.unit.skeleton.get(bone, {}).get("endDirOffset", 0))}\n\t\tcurrent_pose = pose\n\tfor layer in layers:\n\t\tvar sprite')
s=s.replace('model.unit.skeleton[layer.bone]','model.unit.skeleton.get(layer.bone, {})')
a=s.index('func muzzle_position()');s=s[:a]+'''func muzzle_position(index: int = -1, barrel: int = 0) -> Vector2:
	if index < 0: index = weapon_slot
	var weapon: Dictionary = model.weapons[clampi(index, 0, model.weapons.size() - 1)]
	var muzzle: Dictionary = weapon.get("muzzle", {"bone": "Body", "offset": {"x": 0, "y": 0}})
	if muzzle.has("mounts") and not muzzle.mounts.is_empty(): muzzle = muzzle.mounts[barrel % muzzle.mounts.size()]
	if muzzle.has("layer") and sprites.has(muzzle.layer):
		var point: Dictionary = muzzle.get("point", {})
		return sprites[muzzle.layer].to_global(Vector2(float(point.get("x", 0)), float(point.get("y", 0))))
	var base: Dictionary = model.unit.skeleton.get(muzzle.get("bone", "Body"), {})
	var pose: Dictionary = current_pose.get(muzzle.get("bone", "Body"), {})
	var offset: Dictionary = muzzle.get("offset", {})
	var angle := deg_to_rad(float(base.get("endDirOffset", 0)) + float(base.get("drawDirOffset", 0)) + float(pose.get("dir", 0)))
	var local := Vector2(float(base.get("y", 0)) + float(pose.get("y", 0)), float(base.get("x", 0)) + float(pose.get("x", 0)))
	var lateral := float(offset.get("x", 0)) + (float(muzzle.get("alternatingOffsetX", 0)) if barrel % 2 else 0.0)
	local += Vector2(float(offset.get("y", 0)), lateral).rotated(angle)
	return to_global(local)

func layer_visible(layer: Dictionary) -> bool:
	if layer.get("hidden", false): return false
	if layer.get("shieldMounted", false) and not shield_visible: return false
	if actor != null:
		for part in layer.get("requiredParts", []):
			if actor.broken_parts.has(part): return false
	var weapon: Dictionary = model.weapons[clampi(weapon_slot, 0, model.weapons.size() - 1)]
	var vars := {"kit": model.kit, "heldWeapon": weapon.id, "heldAttacking": not attack_clip.is_empty(),
		"weaponDisplayIndex": int(weapon.get("readyDisplayIndex", weapon.get("displayIndex", 0))),
		"shieldVisible": shield_visible, "visorClosed": false, "moving": moving and not dead,
		"thrustActive": boosting and not dead, "sustainedThrust": moving and not dead,
		"onLand": true, "phaseShiftActive": false, "opticalCamouflage": false, "artilleryActive": false}
	if not attack_clip.is_empty(): vars.weaponDisplayIndex = int(weapon.get("displayIndex", vars.weaponDisplayIndex))
	if str(layer.name).contains("Boost") and not boosting: return false
	for key in layer.get("visibleWhen", {}):
		var expected = layer.visibleWhen[key]
		var actual = vars.get(key)
		if expected is Array:
			if not actual in expected: return false
		elif expected is Dictionary:
			if actual == expected.get("not"): return false
		elif actual != expected: return false
	return true
'''
p.write_text(s,encoding='utf8')