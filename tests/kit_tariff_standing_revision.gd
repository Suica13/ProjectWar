extends SceneTree
const Store=preload("res://scripts/core/authored_catalog.gd")
const Resources=preload("res://scripts/core/unit_resources.gd")
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1
 if not ok:failures+=1;push_error(label)
func run():
 var catalog=root.get_node("Catalog")
 var tariffs={"beam":50,"machine_gun":0,"cannon":50,"bazooka":25,"missile":25}
 var report=JSON.parse_string(FileAccess.get_file_as_string("res://artifacts/kit-tariff-report.json"))
 for row in report:
  var data=catalog.definition(row.unit).data
  var v=data.variants.filter(func(value):return value.id==row.kit)[0]
  if row.kind!=null:check(int(v.cost)==tariffs[row.kind],str(row.unit)+"/"+str(row.kit)+" tariff")
  var m=catalog.model({"unit":row.unit,"kit":row.kit})
  check(int(m.cost)==int(v.unit.stats.cost)+int(v.cost),"base plus kit")
 for entry in catalog.entries:
  var data=catalog.definition(entry.id).data
  check(Store.validate(data).is_empty(),"valid authored data "+str(entry.id))
  var backup="res://artifacts/kit-tariff-backup/"+str(entry.id)+".json"
  if FileAccess.file_exists(backup):
   var old=Resources.resolve(JSON.parse_string(FileAccess.get_file_as_string(backup)))
   for i in range(data.variants.size()):check(data.variants[i].unit.stats.cost==old.variants[i].unit.stats.cost,"base cost preserved")
 for unit in ["RGM_79","MS_06F","MS_06F2","MS_09","RGM_79_G"]:
  for v in catalog.definition(unit).data.variants:
   var m=catalog.model({"unit":unit,"kit":v.id})
   check("_AF" in str(m.weapons[m.main_slots[0]].id),unit+" active AF melee "+str(v.id))
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 ui.page=1;ui.render()
 var visual=ui.preview.visual
 check(not visual.model.animations.has("Common_Standing"),"no separate forward-shifted GM standing pose")
 visual.ensure_rig_pose()
 var world=visual.Rig.worlds(visual.model.unit.skeleton,visual.current_pose,visual.rig_rest,true)
 check(is_zero_approx(float(world.LeftLeg.y)),"left leg remains under torso")
 check(is_zero_approx(float(world.RightLeg.y)),"right leg remains under torso")
 check(is_equal_approx(visual.Rig.angle(world.LeftFoot),-8),"foot uses shared MS rest orientation")
 check(visual.pose_for("Common_Idle",0).get("$space", "legacy-model")=="legacy-model","combat idle retains existing animation space")
 for i in range(4):await process_frame
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/kit-tariff-standing.png")
 ui.queue_free();await process_frame
 print("KIT TARIFF AND STANDING checks=",checks," failures=",failures)
 quit(1 if failures else 0)
