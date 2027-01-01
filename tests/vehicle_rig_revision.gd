extends SceneTree
const Rig = preload("res://scripts/core/unit_rig.gd")
const Adapter = preload("res://scripts/core/vehicle_rig_adapter.gd")
const Doc = preload("res://scripts/developer/skeleton_document.gd")
var checks := 0
var failures := 0
var compared := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
 checks += 1
 if not ok: failures += 1; print("FAIL: ",label)
func run():
 create_timer(120).timeout.connect(func(): quit(99))
 var catalog = root.get_node("Catalog")
 var Visual = load("res://scripts/gm_visual.gd")
 for type in Adapter.TYPES.values():
  var template: Dictionary = Doc.Resources.resolve({"$resource":"res://data/library/skeletons/"+type+".json"})
  check(Rig.validate(template).is_empty(), "valid vehicle template")
  var world = Rig.worlds(template, {str(template.Body.parent): {"dir": 45}}, Rig.worlds(template), false)
  check(is_equal_approx(Rig.angle(world.Body), 45.0), "body follows vehicle root")
 var rig = Rig.compile_battle({"Hull":{"parent":""}, "Turret":{"parent":"Hull","endDirOffset":7},
  "Gun":{"parent":"Turret","endDirOffset":-1}, "MG":{"parent":"Hull","endDirOffset":20}})
 var hull := {"Hull":{"dir":18},"Gun":{"height":2,"x":4},"MG":{"y":-1}}
 var unchanged = rig.solve(hull, true, hash(hull)).values.duplicate()
 for rotation in [-179.9, 0.0, 30.5, 179.9]:
  var aimed := hull.merged({"Gun":{"dir":rotation}, "MG":{"dir":-rotation}}, true)
  var live = rig.aim_leaves(hull, aimed, {"Gun":rotation,"MG":-rotation})
  check(live.values == rig.solve(aimed, true, hash(aimed)).values, "independent turret poses")
  check(rig.solve(hull, true, hash(hull)).values == unchanged, "shared hull unchanged")
 check(rig.aim_leaves(hull, hull, {"Turret":1}) == null, "articulated turret needs full solve")
 var adapted := 0
 var configurations := 0
 var ships := 0
 for entry in catalog.entries:
  var definition = catalog.definition(str(entry.id))
  for variant in definition.data.variants:
   if not Adapter.TYPES.has(str(variant.unit.get("vehicleController",{}).get("type",""))): continue
   var skeleton: Dictionary = variant.unit.skeleton
   if not skeleton.values().any(func(b): return b.has("parent")): continue
   check(Rig.validate(skeleton).is_empty(),str(entry.id)+" hierarchy")
   var model = catalog.model({"unit":entry.id,"kit":variant.id})
   if variant.unit.vehicleController.type == "ship":
    var live=Visual.new()
    live.model=model
    root.add_child(live)
    var body=live.sprites.get("Body",live.sprites.get("Hull"))
    var expected=1.36 if str(entry.id)=="GallopClass" else 2.0
    check(body!=null and is_equal_approx(body.global_transform.x.length(),2.6*expected),str(entry.id)+" rendered ship scale")
    check(is_equal_approx(live.scale_at_height(0),live.scale.x),str(entry.id)+" resting ship scale")
    ships+=1
    live.free()
   check(model.unit.layers.all(func(layer): return skeleton.has(layer.bone)),str(entry.id)+" layer mounts")
   var world = Rig.worlds(skeleton,{"Body":{"dir":45}},Rig.worlds(skeleton),false)
   check(world.values().all(func(b):return Vector2(float(b.x),float(b.y)).is_finite()),str(entry.id)+" parent rotation")
   configurations+=1
  if Adapter.TYPES.has(str(definition.data.variants[0].unit.get("vehicleController",{}).get("type",""))): adapted+=1
 print("Ship rigs checked: ",ships)
 check(ships>=27,"all ship rigs checked")
 var old_visual=Visual.new();var new_visual=Visual.new()
 old_visual.model=catalog.model({"unit":"MS_06F2"});new_visual.model=old_visual.model
 root.add_child(old_visual);root.add_child(new_visual)
 var clip_samples:=0
 # Original backups are optional so this regression remains runnable after checkout.
 # When present, compare rendered geometry for EVERY migrated configuration.
 for path in Doc.Store.files("res://artifacts/vehicle-rig-backup/data/units"):
  var doc = Doc.new(); doc.load_unit(path)
  for i in range(doc.raw.variants.size()):
   doc.variant_index=i
   old_visual.model=doc.preview_model()
   new_visual.model=catalog.model({"unit":doc.raw.id,"kit":doc.raw.variants[i].id})
   old_visual.build_model();new_visual.build_model()
   old_visual.weapon_slot=old_visual.model.main_slots[mini(1,old_visual.model.main_slots.size()-1)] if not old_visual.model.main_slots.is_empty() else 0
   new_visual.weapon_slot=old_visual.weapon_slot
   for sample in ["rest","OnMoving","turret_left","turret_right"]:
    var pose: Dictionary = {} if sample=="rest" else old_visual.pose_for(sample,0.17)
    if sample.begins_with("turret_"):
     pose = {}
     for bone in old_visual.model.unit.skeleton:
      if str(bone).begins_with("Turret_"): pose[bone] = {"dir": -60 if sample == "turret_left" else 60}
    old_visual.current_pose=pose;new_visual.current_pose=pose
    old_visual.apply_pose();new_visual.apply_pose()
    for name in old_visual.sprites:
     if not new_visual.sprites.has(name): check(false,str(doc.raw.id)+" missing sprite "+str(name));continue
     var a: Sprite2D=old_visual.sprites[name];var b: Sprite2D=new_visual.sprites[name]
     check(a.visible==b.visible,str(doc.raw.id)+" visibility "+str(name))
     var bone=str(old_visual.layer_specs[name].bone)
     # Untargeted descendants now intentionally follow parents. Explicit legacy
     # targets and the full rest pose must retain their original rendered positions.
     if sample=="rest" or pose.has(bone):
      check(a.position.distance_to(b.position)<0.01 and absf(angle_difference(a.rotation,b.rotation))<0.0001,str(doc.raw.id)+"/"+str(i)+"/"+sample+"/"+str(name)+" pose")
      compared+=1
    clip_samples+=1
   await process_frame
 old_visual.queue_free();new_visual.queue_free()
 var ids=["Type61","WhiteBase","Dopp","ZN_Heli","MusaiClass","Type74"]
 var background=ColorRect.new();background.color=Color("101e28");background.size=root.get_visible_rect().size;root.add_child(background)
 var previews: Array=[]
 for i in range(ids.size()):
  var visual=Visual.new();visual.model=catalog.model({"unit":ids[i]});root.add_child(visual)
  visual.weapon_slot=visual.model.main_slots[mini(1,visual.model.main_slots.size()-1)] if not visual.model.main_slots.is_empty() else 0
  visual.current_pose={};visual.apply_pose();visual.rotation=-PI/2;visual.scale=Vector2.ONE*(0.6 if ids[i] in ["WhiteBase","MusaiClass"] else 3.0)
  visual.position=Vector2(220+(i%3)*410,190+(i/3)*330)
  var label=Label.new();label.text=ids[i];label.position=visual.position+Vector2(-70,95);root.add_child(label)
  previews.append(visual)
 await process_frame;await process_frame
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/vehicle-rig-preview.png")
 print("VEHICLE RIG: %d units, %d configurations, %d sampled poses, %d compared sprites, %d checks, %d failures"%[adapted,configurations,clip_samples,compared,checks,failures])
 quit(1 if failures else 0)
