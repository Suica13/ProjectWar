extends SceneTree
const Doc = preload("res://scripts/developer/skeleton_document.gd")
var failures := 0
var checks := 0
const UNIT = "SkeletonEditorTest"
const RIG = "SkeletonEditorTestRig"
var paths = ["res://data/authored/units/" + UNIT + ".json", Doc.RIG_ROOT + "/" + RIG + ".json"]
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
 checks += 1
 if not ok: failures += 1
 print("PASS: " if ok else "FAIL: ", title)
func run():
 for path in paths:
  if FileAccess.file_exists(path): push_error("Fixture exists: " + path); quit(99); return
 var ui = load("res://scenes/developer/skeleton_editor.tscn").instantiate()
 root.add_child(ui)
 await process_frame
 await process_frame
 var doc = ui.document
 check(not doc.dirty and doc.raw.id == "RGM_79", "standalone scene loads GM")
 check(ui.left.get_global_rect().end.x <= ui.preview.get_global_rect().position.x, "nodes left of preview")
 check(ui.preview.get_global_rect().end.x <= ui.right.get_global_rect().position.x, "properties right of preview")
 check(ui.right.get_global_rect().end.x <= ui.size.x, "three columns fit window")
 var untouched_rigs = doc.raw.variants.map(func(v): return Doc.Resources.resolve(v.unit.skeleton))
 var reference = doc.raw.variants[0].weapons.duplicate(true)
 check(doc.clone_unit(UNIT, "Skeleton editor fixture").is_empty(), "create unit from existing configuration")
 check(doc.add_bone("Sensor").is_empty(), "add bone")
 check(not doc.add_bone("Sensor").is_empty(), "reject duplicate bone")
 var texture = "res://assets/units/RGM_79/textures/RGM_79_Head_1.png"
 check(doc.bind_texture("Sensor", texture).is_empty(), "bind project texture under bone")
 check(not doc.remove_bone("Sensor").is_empty(), "prevent dangling texture binding")
 check(doc.save_rig(RIG).is_empty(), "save reusable rig independently")
 check(not doc.save_rig(RIG).is_empty(), "protect shared template from overwrite")
 check(doc.unit().skeleton.get("$resource", "").ends_with(RIG + ".json"), "unit references rig")
 check(doc.add_bone("Extra").is_empty(), "add optional mount")
 doc.bind_texture("Extra", texture)
 check(not doc.apply_rig(paths[1]).is_empty(), "reject incompatible rig without dropping attachments")
 doc.remove_layer(doc.unit().layers.size() - 1)
 check(doc.remove_bone("Extra").is_empty(), "remove unbound bone")
 check(doc.apply_rig(paths[1]).is_empty(), "assign compatible rig")
 var bones = doc.bones(); bones.Sensor.x = 13; bones.Sensor.y = 8
 doc.set_bones(bones)
 check(doc.unit().skeleton.overrides.Sensor.x == 13, "unit-specific bone adjustment stored as override")
 var shared = Doc.Resources.resolve({"$resource": paths[1]})
 check(shared.Sensor.x == 0, "unit adjustment does not mutate shared rig")
 var layer = doc.resolved_unit().layers[-1]
 layer.rotation = 25; layer.offset = {"x": 2, "y": -3}
 doc.set_layer(doc.unit().layers.size() - 1, layer)
 check(doc.save_unit().is_empty(), "validate and save unit")
 check(not doc.dirty, "save clears dirty state")
 var disk = JSON.parse_string(FileAccess.get_file_as_string(paths[0]))
 check(disk.variants[0].weapons == reference, "shared weapon references preserved verbatim")
 var catalog = root.get_node("Catalog")
 catalog.reload_authored()
 check(catalog.index.has(UNIT), "new unit registered in game catalog")
 # The edited variant can differ from the unit’s default kit.
 var model = catalog.model({"unit": UNIT,"kit":disk.variants[0].id})
 check(model.unit.skeleton.Sensor.x == 13 and model.unit.skeleton.Sensor.y == 8, "runtime loads rig plus overrides")
 check(model.unit.layers.any(func(l): return l.bone == "Sensor" and l.rotation == 25), "runtime loads texture transforms")
 var reopened = Doc.new(); reopened.load_unit(paths[0])
 check(reopened.bones().Sensor.x == 13, "editor reopens saved rig")
 for i in range(1, reopened.raw.variants.size()):
  reopened.variant_index = i
  check(reopened.bones() == untouched_rigs[i], "reopened variant %d retains original bones" % i)
  var alternate = catalog.model({"unit": UNIT, "kit": str(reopened.raw.variants[i].id)})
  check(alternate.unit.skeleton == untouched_rigs[i], "runtime variant %d retains original bones" % i)
 check(reopened.save_unit().is_empty(), "second save preserves references")
 ui.sync_pickers()
 ui.bone = "Sensor"; ui.layer_index = doc.unit().layers.size() - 1; ui.refresh()
 await process_frame
 await process_frame
 check(ui.preview.stage.get_child_count() > 0, "preview creates texture sprites")
 check(ui.preview.overlay.z_index > 4000, "bone handles draw above texture layers")
 if DisplayServer.get_name() != "headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/skeleton-editor.png")
 ui.queue_free()
 await process_frame
 for path in paths:
  for suffix in ["", ".bak", ".tmp"]:
   if FileAccess.file_exists(path + suffix): DirAccess.remove_absolute(path + suffix)
 catalog.reload_authored()
 print("Skeleton editor: %d checks, %d failures" % [checks, failures])
 quit(1 if failures else 0)
