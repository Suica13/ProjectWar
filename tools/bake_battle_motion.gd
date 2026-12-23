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

func bake(model: Dictionary) -> void:
	var unit: Dictionary = model.unit
	if not unit.skeleton.values().any(func(b): return b.has("parent")): return
	var rig := Rig.compile_battle(unit.skeleton)
	if rig == null: return
	kits += 1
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
			bake(catalog.model({"unit":entry.id,"kit":kit.id}))
	if verify:
		print("MOTION CHECK kits=",kits," tracks=",index.size()," frames=",frames," identical=",not failed)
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
	print("MOTION kits=",kits," clips=",samples.size()," tracks=",index.size()," frames=",frames," bytes=",bytes)
	quit()
