extends SceneTree
const Rig = preload("res://scripts/core/unit_rig.gd")
const Adapter = preload("res://scripts/core/humanoid_rig_adapter.gd")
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
 var template: Dictionary = Doc.Resources.resolve({"$resource":Adapter.TEMPLATE})
 check(Rig.validate(template).is_empty(),"shared humanoid template")
 var probe = template.duplicate(true); probe.Body.parent="RightArm"
 check(not Rig.validate(probe).is_empty(),"cycle rejected")
 var patch = Doc.Resources.difference({"condition":"a"},{"condition":["a","b"]})
 check(Doc.Resources.apply_patch({"condition":"a"},patch)=={"condition":["a","b"]},"scalar/list override survives")
 var adapted := 0
 var configurations := 0
 for entry in catalog.entries:
  var definition = catalog.definition(str(entry.id))
  for variant in definition.data.variants:
   var skeleton: Dictionary = variant.unit.skeleton
   if not skeleton.values().any(func(b): return b.has("parent")): continue
   check(Rig.validate(skeleton).is_empty(),str(entry.id)+" hierarchy")
   var model = catalog.model({"unit":entry.id,"kit":variant.id})
   check(model.unit.layers.all(func(layer): return skeleton.has(layer.bone)),str(entry.id)+" layer mounts")
   var world = Rig.worlds(skeleton,{"Body":{"dir":45}},Rig.worlds(skeleton),false)
   check(world.values().all(func(b):return Vector2(float(b.x),float(b.y)).is_finite()),str(entry.id)+" parent rotation")
   configurations+=1
  if definition.data.variants[0].unit.skeleton.values().any(func(b): return b.has("parent")):adapted+=1
 for id in Adapter.SPECIAL_CHASSIS:
  check(not catalog.model({"unit":id}).unit.skeleton.values().any(func(b):return b.has("parent")),id+" specialized chassis unchanged")
 var old_visual=Visual.new();var new_visual=Visual.new()
 old_visual.model=catalog.model({"unit":"MS_06F2"});new_visual.model=old_visual.model
 root.add_child(old_visual);root.add_child(new_visual)
 var clip_samples:=0
 # Original backups are optional so this regression remains runnable after checkout.
 # When present, compare rendered geometry for EVERY migrated configuration.
 for path in Doc.Store.files("res://artifacts/humanoid-rig-backup/data/units"):
  var doc = Doc.new(); doc.load_unit(path)
  for i in range(doc.raw.variants.size()):
   doc.variant_index=i
   old_visual.model=doc.preview_model()
   new_visual.model=catalog.model({"unit":doc.raw.id,"kit":doc.raw.variants[i].id})
   old_visual.build_model();new_visual.build_model()
   old_visual.weapon_slot=old_visual.model.main_slots[mini(1,old_visual.model.main_slots.size()-1)] if not old_visual.model.main_slots.is_empty() else 0
   new_visual.weapon_slot=old_visual.weapon_slot
   for sample in ["rest","Common_Idle","OnMovingWalk","OnMoving","Guard"]:
    var pose: Dictionary = {} if sample=="rest" else old_visual.pose_for(sample,0.17)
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
 var ids=["MS_06F2","MS_09","RX_77_2","RGM_79_G_SP","MSM_03","RX_78_2"]
 var background=ColorRect.new();background.color=Color("101e28");background.size=root.get_visible_rect().size;root.add_child(background)
 var previews: Array=[]
 for i in range(ids.size()):
  var visual=Visual.new();visual.model=catalog.model({"unit":ids[i]});root.add_child(visual)
  visual.weapon_slot=visual.model.main_slots[mini(1,visual.model.main_slots.size()-1)] if not visual.model.main_slots.is_empty() else 0
  visual.current_pose={};visual.apply_pose();visual.rotation=-PI/2;visual.scale=Vector2.ONE*3
  visual.position=Vector2(220+(i%3)*410,190+(i/3)*330)
  var label=Label.new();label.text=ids[i];label.position=visual.position+Vector2(-70,95);root.add_child(label)
  previews.append(visual)
 await process_frame;await process_frame
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/humanoid-rig-preview.png")
 print("HUMANOID RIG: %d units, %d configurations, %d sampled poses, %d compared sprites, %d checks, %d failures"%[adapted,configurations,clip_samples,compared,checks,failures])
 quit(1 if failures else 0)
