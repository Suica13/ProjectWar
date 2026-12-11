extends SceneTree
const Rig=preload("res://scripts/core/unit_rig.gd")
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;push_error(label)
func run():
 var reference=JSON.parse_string(FileAccess.get_file_as_string("res://artifacts/duel-rgm79-bindings.json"))
 var bones=JSON.parse_string(FileAccess.get_file_as_string("res://artifacts/duel-reference-rig.json"))
 var shared=JSON.parse_string(FileAccess.get_file_as_string("res://data/library/skeletons/ProjectDuel_Humanoid.json"))
 for leg in ["LeftLeg","RightLeg","LeftFoot","RightFoot"]:bones[leg]=shared[leg]
 var catalog=root.get_node("Catalog")
 for variant in catalog.definition("RGM_79").data.variants:
  var model=catalog.model({"unit":"RGM_79","kit":variant.id})
  for id in bones:
   if id in ["LeftWeapon","RightWeapon"]:continue
   var actual=model.unit.skeleton[id]
   check(is_equal_approx(float(actual.x),float(bones[id].x)) and is_equal_approx(float(actual.y),float(bones[id].y)),"reference local position "+id)
   check(Rig.parent_name(actual)==Rig.parent_name(bones[id]),"reference parent "+id)
  for layer in model.unit.layers:
   var key=str(layer.texture).get_basename()+"|"+str(layer.bone)
   if not reference.has(key):continue
   var expected=reference[key];var offset=layer.get("offset",{})
   check(is_equal_approx(float(offset.get("x",0)),float(expected.offset.x)) and is_equal_approx(float(offset.get("y",0)),float(expected.offset.y)),"reference sprite position "+key)
   check(is_equal_approx(float(layer.order),float(expected.order)),"reference sprite order "+key)
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 ui.page=0;ui.render()
 for i in range(4):await process_frame
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/rgm-body-bindings.png")
 ui.queue_free();await process_frame
 print("RGM BODY checks=",checks," failures=",failures)
 quit(1 if failures else 0)
