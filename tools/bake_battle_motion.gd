extends SceneTree
## godot --headless --path . --script res://tools/bake_battle_motion.gd
const Archive = preload("res://scripts/core/battle_motion_archive.gd")
const Sampler = preload("res://scripts/core/pose_sampler.gd")
const Rig = preload("res://scripts/core/unit_rig.gd")
const COMMON := ["Common_Idle", "OnMovingWalk", "OnMoving", "OnMovingReversing",
	"Guard", "Common_Dead", "Common_Daze", "Common_Stagger", "Common_Stun",
	"Common_System_A", "Melee_Clash", "Common_Guard_A_L", "QuitPilot", "EnterPilot",
	"NoPilotIdle", "Common_Shoot_A", "Common_Shoot_A_L", "Common_Shoot_A_FA",
	"Common_Melee_A", "Common_Melee_F", "Common_Push_A", "Common_Push_A_Lv2"]
var output: FileAccess
var index := {}
var samples := {}
var kits := 0
var forms := 0
var available_forms := 0
var frames := 0
var failed := false
var verify := "--verify" in OS.get_cmdline_user_args()

func _initialize() -> void:
	Archive.disabled = not verify
	call_deferred("run")

func write_block(key: String, track: PackedFloat64Array) -> void:
	if track.is_empty() or index.has(key): return
	if verify:
		if Archive.read_track(key, 1).to_byte_array() != track.to_byte_array():
			push_error("Missing or stale motion block " + key)
			failed = true
		index[key] = true
		return
	var raw := track.to_byte_array()
	if raw.size() > Archive.MAX_TRACK_BYTES:
		push_error("Oversize motion track " + key)
		failed = true
		return
	var data := raw.compress(FileAccess.COMPRESSION_ZSTD)
	index[key] = PackedInt64Array([output.get_position(),data.size(),raw.size(),hash(data)])
	output.store_buffer(data)

func collect_clips(data: Variant, names: Dictionary) -> void:
	if data is Dictionary:
		for key in data:
			var item = data[key]
			if item is String and str(key).to_lower().ends_with("clip"):
				names[item] = true
			elif item is Dictionary or item is Array:
				collect_clips(item,names)
	elif data is Array:
		for item in data: collect_clips(item,names)

# Enumerate the same flat authored_form keys that Catalog.model can restore.
# Preserve the original unit + kit across separation. Only ejection can be
# resolved through an intermediate hull. Do not follow an arbitrary graph of
# linked chassis (an editor draft may contain a back edge or an invalid id).
static func _target_exists(catalog, root_id: String, source: String, target: String) -> bool:
	if target.is_empty() or target == source or target == root_id: return false
	if target == "MTank_Top": return source == "MTank"
	if catalog.index.has(target): return true
	# These are the private hulls accepted by Catalog.purged_model even
	# without a catalog row. Never let an invalid id select the default GM.
	if not ((source == "RGM_79FP" and target == "RGM_79C") or target in [
			"FF_X7","FF_X_II","FF_X_II_FB","FF_X_II_GP00","MSN_02_Head","RX_78GP03S","FA_78_1_NA"]):
		return false
	return ResourceLoader.exists("res://resources/units/" + target + ".tres")

static func _resolve_form(catalog, config: Dictionary, source: Dictionary, spec: Dictionary) -> Dictionary:
	var id := str(spec.get("id", ""))
	if id.is_empty() or not spec.get("permanent",false): return {}
	var kind := str(spec.get("type",""))
	var target := str(spec.get("targetUnit",""))
	var linked := kind in ["armor_purge","ejection"]
	if linked:
		if not _target_exists(catalog,config.unit,source.unit.id,target): return {}
	elif not spec.get("form") is Dictionary or spec.form.is_empty():
		return {}
	var next := config.duplicate()
	next.authored_form = id
	var result: Dictionary = catalog.model(next)
	if linked and result.unit.id != target: return {}
	return result

static func models_for_kit(catalog, unit_id: String, kit_id: String) -> Dictionary:
	var config := {"unit":unit_id,"kit":kit_id}
	var base: Dictionary = catalog.model(config)
	var models := {"":base}
	var direct_exit := {}
	var purge := {}
	var seen := {}
	for spec in base.unit.get("abilities",[]):
		var id := str(spec.get("id",""))
		if spec.get("type") == "armor_purge" and purge.is_empty(): purge = spec
		if id.is_empty() or seen.has(id) or not spec.get("permanent",false): continue
		seen[id] = true
		if id == "ejection":
			direct_exit = spec
			continue
		var next := _resolve_form(catalog,config,base,spec)
		if not next.is_empty(): models[id] = next
	# Catalog resolves an ejected snapshot against the first stripped hull
	# with an ejection skill, even if the initial unit had no such skill.
	var source := base
	if not purge.is_empty():
		var hull: Dictionary = models.get(purge.get("id",""),{})
		if hull.is_empty(): return models
		for skill in hull.unit.get("abilities",[]):
			if skill.get("type") != "ejection": continue
			source = hull
			direct_exit = skill if skill.get("id") == "ejection" else {}
			break
	if not direct_exit.is_empty():
		var ejected := _resolve_form(catalog,config,source,direct_exit)
		if not ejected.is_empty(): models["ejection"] = ejected
	return models

func bake(model: Dictionary, alternate: bool) -> void:
	var unit: Dictionary = model.unit
	if not unit.skeleton.values().any(func(b): return b.has("parent")): return
	var rig := Rig.compile_battle(unit.skeleton)
	if rig == null: return
	if alternate: forms += 1
	else: kits += 1
	var names := {}
	for name in COMMON: names[name] = true
	collect_clips(model.weapons,names)
	for name in unit.get("animationBindings",{}): names[name] = true
	for name in unit.get("animationOverrides",{}): names[name] = true
	var rig_key := Archive.digest(unit.skeleton)
	for name in names:
		var resolved = unit.get("animationBindings",{}).get(name,name)
		var clip: Dictionary = unit.get("animationOverrides",{}).get(resolved,model.animations.get(resolved,{}))
		if clip.is_empty(): continue
		var clip_key := Archive.digest(clip)
		var legacy: bool = clip.get("space",unit.get("rig",{}).get("animationSpace","legacy-model")) != "local"
		var key := rig_key + ("M" if legacy else "L") + clip_key
		if index.has(key): continue
		if not samples.has(clip_key):
			var sampler := Sampler.new(clip,0)
			var count := 1 if sampler.curves.is_empty() else roundi(sampler.duration*60.0)+1
			var poses := []
			var channels := PackedFloat64Array()
			for i in count:
				poses.append(sampler.sample(i/60.0))
				channels.append_array(sampler.values)
			write_block(clip_key,channels)
			samples[clip_key] = poses
		var solved := PackedFloat64Array()
		for pose in samples[clip_key]:
			solved.append_array(rig._evaluate(pose,legacy).values)
			frames += 1
		write_block(key,solved)

func run() -> void:
	var tmp := Archive.PATH + ".tmp"
	if not verify:
		output = FileAccess.open(tmp,FileAccess.WRITE)
		if output == null:
			push_error("Cannot write " + tmp)
			quit(1)
			return
		output.store_buffer(Archive.VERSION.to_ascii_buffer())
		output.store_64(0)
	var catalog = root.get_node("Catalog")
	for entry in catalog.entries:
		for kit in entry.kits:
			var models := models_for_kit(catalog,entry.id,kit.id)
			available_forms += models.size() - 1
			for key in models: bake(models[key],key != "")
	if verify:
		print("MOTION CHECK kits=",kits," tracks=",index.size()," frames=",frames," identical=",not failed," forms=",forms," available_forms=",available_forms)
		quit(1 if failed or frames==0 else 0)
		return
	var offset := output.get_position()
	output.store_var(index,false)
	var bytes := output.get_position()
	output.seek(4)
	output.store_64(offset)
	output.flush()
	failed = failed or output.get_error()!=OK or frames==0
	output.close()
	if failed or DirAccess.rename_absolute(tmp,Archive.PATH)!=OK:
		push_error("Failed to publish motion pack")
		quit(1)
		return
	print("MOTION kits=",kits," clips=",samples.size()," tracks=",index.size()," frames=",frames," bytes=",bytes," forms=",forms," available_forms=",available_forms)
	quit()
