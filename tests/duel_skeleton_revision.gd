extends SceneTree
const Rig = preload("res://scripts/core/unit_rig.gd")
const Doc = preload("res://scripts/developer/skeleton_document.gd")
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(ok: bool, text: String):
 checks += 1
 if not ok: failures += 1
 print("PASS: " if ok else "FAIL: ", text)
func run():
 create_timer(45).timeout.connect(func(): quit(99))
 var Visual = load("res://scripts/gm_visual.gd")
 var catalog = root.get_node("Catalog")
 var model = catalog.model({"unit": "RGM_79"})
 var bones: Dictionary = model.unit.skeleton
 check(bones.size() == 25, "Duel skeleton includes limbs and weapon roots")
 check(bones.LeftArm.parent == "Body" and bones.LeftShoulder.parent == "LeftArm", "Duel arm and shoulder hierarchy")
 check(bones.LeftFoot.parent == "LeftLeg" and bones.LeftLeg.parent == "Pelvis", "Duel leg hierarchy")
 check(bones.Head.parent == "", "head is an independent framework root as in Duel")
 check(is_equal_approx(bones.RightArm.x, 9.0) and is_equal_approx(bones.ArmR_WeaponRoot.y, 11.55), "GM uses shared limb spacing and hand depth")
 check(model.unit.layers.any(func(l): return str(l.get("bone", "")) == "ArmR_WeaponRoot"), "equipped weapon binds to dedicated hand root")
 check(model.unit.layers.any(func(l): return l.name == "Shield" and l.bone == "ArmL_WeaponRoot"), "shield binds to dedicated left hand root")
 for variant in catalog.definition("RGM_79").data.variants:
  var view = Visual.new()
  view.model = catalog.model({"unit":"RGM_79", "kit":variant.id})
  root.add_child(view)
  view.current_pose = view.pose_for("Common_Idle", 0.0)
  view.apply_pose()
  for side in ["L","R"]:
   var arm = view.sprites["Arm"+side]
   var shoulder = view.sprites["Shoulder"+side]
   check(arm.position.is_equal_approx(shoulder.position) and arm.visible and shoulder.visible, str(variant.id)+" shoulder aligned "+side)
  view.queue_free()
 var rest = Rig.worlds(bones)
 var moving = Rig.worlds(bones, {"Body": {"dir": 90}}, rest, false)
 var expected = Vector2(rest.ArmR_WeaponRoot.y, rest.ArmR_WeaponRoot.x).rotated(PI / 2)
 check(Vector2(moving.ArmR_WeaponRoot.y, moving.ArmR_WeaponRoot.x).is_equal_approx(expected), "body rotation carries hand weapon roots")
 check(moving.LeftFoot == rest.LeftFoot, "body rotation does not move lower body")
 var legacy = Rig.worlds(bones, {"Body": {"dir": 40}, "LeftArm": {"x": 3, "dir": 20}}, rest, true)
 check(is_equal_approx(legacy.LeftArm.x, rest.LeftArm.x + 3) and is_equal_approx(Rig.angle(legacy.LeftArm), 20), "existing model-space animation targets are not rotated twice")
 check(is_equal_approx(Rig.angle(legacy.ArmL_WeaponRoot), 20), "unkeyed hand mount follows keyed arm")
 var invalid = bones.duplicate(true); invalid.Body.parent = "LeftShoulder"
 check(not Rig.validate(invalid).is_empty(), "reject cyclic parent hierarchy")
 var doc = Doc.new(); doc.load_unit("res://data/units/RGM_79.json")
 check(not doc.remove_bone("Body").is_empty(), "cannot delete occupied parent")
 check(not doc.reparent("Body", "LeftArm").is_empty(), "editor rejects cyclic reparent")
 var before = Rig.worlds(doc.bones())
 check(doc.reparent("Head_WeaponRoot", "RightArm").is_empty(), "reparent valid mount")
 var after = Rig.worlds(doc.bones())
 check(Vector2(before.Head_WeaponRoot.x,before.Head_WeaponRoot.y).is_equal_approx(Vector2(after.Head_WeaponRoot.x,after.Head_WeaponRoot.y)), "reparent preserves world location")
 var visual = Visual.new(); visual.model = model.duplicate(true); root.add_child(visual)
 visual.current_pose = {"$space": "local", "Body": {"dir": 35}}; visual.apply_pose()
 visual.model.weapons[0].muzzle = {"bone": "ArmR_WeaponRoot", "offset": {"x": 0, "y": 0}}
 visual.model.weapons[0].parameters = {}
 var point = visual.muzzle_position(0)
 var resolved = Rig.worlds(bones, visual.current_pose)
 check(point.is_equal_approx(visual.to_global(Vector2(resolved.ArmR_WeaponRoot.y, resolved.ArmR_WeaponRoot.x))), "muzzle uses same hierarchy as sprites")
 for clip in ["Common_Idle", "OnMovingWalk", "Common_Melee_A"]:
  visual.current_pose = visual.pose_for(clip, 0.15); visual.apply_pose()
  check(visual.sprites.values().all(func(sprite): return sprite.position.is_finite()), "finite transforms for " + clip)
 visual.queue_free()
 var ui = load("res://scenes/developer/skeleton_editor.tscn").instantiate(); root.add_child(ui)
 await process_frame; await process_frame
 ui.bone = "RightArm"; ui.refresh()
 await process_frame; await process_frame
 check(ui.tree.get_selected().get_parent().get_text(0) == "Body", "editor tree shows actual parent")
 check(is_equal_approx(ui.preview.stage.rotation, -PI/2), "preview faces reference orientation")
 check(ui.preview.stage.get_child_count() < ui.document.unit().layers.size(), "preview hides unequipped and conditional layers")
 if DisplayServer.get_name() != "headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/duel-skeleton-editor.png")
 ui.queue_free(); await process_frame
 print("DUEL SKELETON: %d checks, %d failures" % [checks, failures])
 quit(1 if failures else 0)
