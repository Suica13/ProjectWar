extends SceneTree
const Doc = preload("res://scripts/developer/skeleton_document.gd")
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, message: String):
 if not ok: failures += 1; push_error(message)
func run():
 var ui = load("res://scenes/developer/skeleton_editor.tscn").instantiate(); root.add_child(ui)
 await process_frame
 var preview = ui.preview
 for id in ["RGM_79", "MS_06F", "MS_06F2", "MSM_03", "MSM_04", "Type61", "ZN_Heli"]:
  ui.load_unit(id)
  check(not preview.animation_names().is_empty(), id + " animation list")
  for clip in preview.animation_names():
   preview.select_animation(clip)
   preview.seek(preview.duration * 0.5)
   var pose = preview.rig_visual.pose_for(clip, preview.playback_time, false) if preview.duration > 0 else {}
   var expected = Doc.Rig.worlds(preview.unit.skeleton, pose, preview.rig_visual.rig_rest, true)
   check(expected == preview.world_bones, "preview matches runtime bone sampling")
   check(preview.world_bones.values().all(func(b): return Vector2(b.x,b.y).is_finite()), id + "/" + clip)
   check(preview.stage.get_children().all(func(s): return s.position.is_finite()), "finite sprites")
  preview.select_animation(preview.animation_names()[0])
  if preview.duration > 0:
   preview.looping = false; preview.playing = true; preview._process(preview.duration * 2)
   check(not preview.playing and is_equal_approx(preview.playback_time, preview.duration), "non-loop stops")
   preview.looping = true; preview.playing = true; preview.seek(0); preview._process(preview.duration * 1.25)
   check(is_equal_approx(preview.playback_time, preview.duration * 0.25), "loop wraps")
   preview.playing = false; var time = preview.playback_time; preview._process(1)
   check(is_equal_approx(time, preview.playback_time), "pause holds")
  check(not ui.document.dirty, "preview does not modify data")
  print("PREVIEW ", id, " clips=", preview.animation_names().size())
 ui.load_unit("RGM_79")
 # The editor opens the authored variant, whose bone overrides can be
 # inline. Check the shared reference on the original catalog definition.
 var source := Doc.new()
 source.load_unit("res://data/units/RGM_79.json")
 check(source.unit().skeleton["$resource"].ends_with("ProjectDuel_Humanoid.json"), "RGM uses common MS rig")
 check(ui.document.bones() == preview.unit.skeleton, "active rig resolves the editor's authored overrides")
 check(not FileAccess.file_exists("res://data/library/skeletons/ProjectDuel_RGM_79.json"), "no independent RGM template")
 preview.select_animation("OnMovingWalk"); preview.seek(preview.duration * 0.3)
 var before = preview.world_bones.duplicate(true)
 ui.update_preview()
 check(before == preview.world_bones, "editing selection preserves sampled pose")
 if DisplayServer.get_name() != "headless":
  await process_frame; await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/skeleton-animation-preview.png")
 ui.queue_free()
 print("ANIMATION PREVIEW failures=", failures)
 quit(1 if failures else 0)
