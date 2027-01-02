extends SceneTree
# Compare cached tracks and moving-fire combinations to the full solver.
const Rig = preload("res://scripts/core/unit_rig.gd")
const Baker = preload("res://tools/bake_battle_motion.gd")
# Include a generated hull, a private hull, and an armor purge.
const ROUTES := {
	"MTank":{"ejection":"MTank_Top"},
	"MSN_02":{"ejection":"MSN_02_Head"},
	"FA_78_3":{"armor_purge":"RX_78_7"}
}

func _initialize() -> void:
	call_deferred("run")

func run() -> void:
	var catalog = root.get_node("Catalog")
	var visual = load("res://scripts/gm_visual.gd").new()
	var kits := 0
	var forms := 0
	var combined := 0
	var fallback := 0
	var failures := 0
	var dynamic_frames := 0
	var checked := {}
	for entry in catalog.entries:
		for kit in entry.kits:
			var cases := Baker.models_for_kit(catalog, entry.id, kit.id)
			if entry.id=="FA_78_1" and (cases.has("armor_purge") or cases.has("ejection")):
				push_error("Unexpected FA-78-1 separation")
				failures += 1
			for key in ROUTES.get(entry.id,{}):
				if not cases.has(key) or cases[key].unit.id != ROUTES[entry.id][key]:
					push_error("Missing separation %s %s %s" % [entry.id,kit.id,key])
					failures += 1
			for form: String in cases:
				var model: Dictionary = cases[form]
				var label := "%s/%s" % [entry.id, form] if not form.is_empty() else str(entry.id)
				var skeleton: Dictionary = model.unit.skeleton
				if not skeleton.values().any(func(b): return b.has("parent")): continue
				var rig := Rig.compile_battle(skeleton)
				if rig.solver and not checked.has(rig):
					checked[rig] = true
					var solver = rig.solver
					rig.solver = null
					# Sparse, overlapping channels stress unkeyed sockets, heights,
					# keyed zero values, and both local and model-space angles.
					for i in 40:
						var dynamic := {}
						for j in rig.bones.size():
							if (i+j)%4 != 0: continue
							dynamic[rig.bones[j].id] = {"x":sin(i+j), "y":cos(i-j), "height":i*0.025, "dir":(i-j)*8.23}
						for legacy in [true, false]:
							var expected := rig._evaluate(dynamic, legacy)
							var actual: PackedFloat64Array = solver.evaluate(rig.numeric_channels(dynamic), legacy)
							dynamic_frames += 1
							if expected.values != actual:
								if failures < 4: push_error("Dynamic pose mismatch %s %d %s" % [label, i, legacy])
								failures += 1
					rig.solver = solver
				visual.model = model
				visual.local_clips.clear()
				visual.battle_rig = rig
				visual.default_legacy = model.unit.get("rig",{}).get("animationSpace","legacy-model") != "local"
				if form.is_empty(): kits += 1
				else: forms += 1
				for slot in model.main_slots:
					var clip = model.weapons[slot].get("clip", "")
					if not clip is String or clip.is_empty(): continue
					for time in [0.0, 0.13, 0.47]:
						var pose: Dictionary = visual.pose_for(clip,time,false)
						if visual.last_sample == null: continue
						var upper = visual._baked(visual.last_sample)
						if upper.values != rig.solve(pose,upper.legacy,hash(pose)).values:
							push_error("%s %s %s cached track differs" % [label, kit.id, clip])
							failures += 1
						for walk in ["OnMovingWalk","OnMoving"]:
							var legs: Dictionary = visual.pose_for(walk,time)
							if visual.last_sample == null: continue
							var lower = visual._baked(visual.last_sample)
							var mixed := pose.duplicate()
							for id in Rig.BattleRig.LEGS: mixed[id] = legs.get(id,{})
							var frame := rig.combine_legs(mixed,upper,lower)
							if frame == null:
								fallback += 1
								continue
							combined += 1
							if frame.values != rig.solve(mixed,upper.legacy,hash(mixed)).values:
								push_error("%s %s %s %s moving pose differs" % [label, kit.id, clip, walk])
								failures += 1
	if Baker._target_exists(catalog,"FA_78_3","RX_78_7","FA_78_3") \
			or Baker._target_exists(catalog,"MTank","MTank","MTank") \
			or Baker._target_exists(catalog,"RX_78_2","RX_78_2","__missing_unit__"):
		push_error("Invalid or cyclic separation target")
		failures += 1
	visual.free()
	print("BAKED MOTION kits=",kits," combined=",combined," fallback=",fallback," dynamic=",dynamic_frames," failures=",failures," forms=",forms)
	quit(1 if combined == 0 or forms == 0 or failures > 0 else 0)
