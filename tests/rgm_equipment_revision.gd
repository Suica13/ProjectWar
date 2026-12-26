extends SceneTree
const Doc = preload("res://scripts/developer/skeleton_document.gd")
const Builder = preload("res://scripts/core/loadout_builder.gd")
var failures := 0
var checks := 0
func check(ok: bool, label: String):
 checks += 1
 if not ok: failures += 1; print("FAIL: ", label)
func _initialize(): call_deferred("run")
func run():
 create_timer(60).timeout.connect(func(): quit(99))
 var Visual = load("res://scripts/gm_visual.gd")
 var catalog = root.get_node("Catalog")
 var doc = Doc.new(); doc.load_unit("res://data/units/RGM_79.json")
 # Editing a transform must not overwrite equipment-owned visibility metadata.
 for variant in doc.raw.variants:
  doc.variant_index = doc.raw.variants.find(variant)
  for i in range(doc.unit().layers.size()):
   var layer: Dictionary = doc.resolved_unit().layers[i]
   if not doc.unit().layers[i].has("$visual"): continue
   var before: Dictionary = {}
   for source in variant.loadout.layers:
    var candidate: Dictionary = Doc.Resources.resolve(source)
    if candidate.name == layer.name: before = candidate; break
   layer.rotation = float(layer.get("rotation",0)) + 5
   doc.set_layer(i,layer)
   for source in variant.loadout.layers:
    var after: Dictionary = Doc.Resources.resolve(source)
    if after.name != layer.name: continue
    for key in ["hidden","visibleWhen","equipmentOwners"]:
     check(Doc.Resources.values_equal(before.get(key),after.get(key)), "edit preserves "+key+" "+str(layer.name))
    check(is_equal_approx(float(after.rotation),float(layer.rotation)), "edited rotation synchronized")
 var original = Doc.new(); original.load_unit("res://artifacts/RGM_79-before-duel-rig.json")
 var old_data: Dictionary = Doc.Resources.resolve(original.raw)
 old_data.variants=old_data.variants.filter(func(v):return not str(v.id).begins_with("__preset_ai"))
 var a=Visual.new();var b=Visual.new()
 a.model=catalog.model({"unit":"RGM_79"});b.model=a.model
 root.add_child(a);root.add_child(b)
 var configurations := 0
 for variant in old_data.variants:
  var configs: Array = [{"unit":"RGM_79","kit":variant.id}]
  for pair in [["main_slots","main_options","default_main"],["secondary_slots","secondary_options","default_secondary"]]:
   for slot in range(variant.loadout.get(pair[1],[]).size()):
    for choice in variant.loadout[pair[1]][slot]:
     var config={"unit":"RGM_79","kit":variant.id}
     config[pair[0]]=variant.loadout[pair[2]].duplicate();config[pair[0]][slot]=choice;configs.append(config)
  for config in configs:
   a.model=Builder.build(variant,config);a.model.animations=old_data.animations
   b.model=catalog.model(config)
   a.build_model();b.build_model()
   for slot in b.model.main_slots + b.model.secondary_slots:
    a.weapon_slot=slot;b.weapon_slot=slot
    for sample in ["rest","Common_Idle","Common_Melee_A"]:
     var pose: Dictionary = {} if sample=="rest" else a.pose_for(sample,0.15)
     a.current_pose=pose;b.current_pose=pose
     a.attack_clip="" if sample!="Common_Melee_A" else sample;b.attack_clip=a.attack_clip
     a.apply_pose();b.apply_pose()
     for layer in a.model.unit.layers:
      if layer.get("equipmentOwners",[]).is_empty() and layer.name!="Shield":continue
      check(a.sprites.has(layer.name)==b.sprites.has(layer.name), str(layer.name)+" instantiated for equipped loadout")
      if not a.sprites.has(layer.name) or not b.sprites.has(layer.name): continue
      var sa: Sprite2D=a.sprites[layer.name];var sb: Sprite2D=b.sprites[layer.name]
      var label=str(variant.id)+"/"+str(slot)+"/"+sample+"/"+str(layer.name)
      check(sa.visible==sb.visible,label+" visibility")
      if sa.visible and (sample=="rest" or pose.has(layer.bone)):
       check(sa.position.distance_to(sb.position)<0.3,label+" position "+str(sa.position)+" -> "+str(sb.position))
       check(sb.texture!=null,label+" texture")
   configurations+=1
   await process_frame
 a.queue_free();b.queue_free()
 if DisplayServer.get_name() != "headless":
  var background=ColorRect.new();background.color=Color("101e28");background.size=root.get_visible_rect().size;root.add_child(background)
  for i in range(6):
   var v=Visual.new();v.model=catalog.model({"unit":"RGM_79","kit":old_data.variants[i/2].id});root.add_child(v)
   v.weapon_slot=v.model.main_slots[mini(i%2,v.model.main_slots.size()-1)]
   v.current_pose=v.pose_for("Common_Idle",0.1);v.apply_pose();v.rotation=-PI/2;v.scale=Vector2.ONE*4
   v.position=Vector2(210+(i%3)*420,175+(i/3)*340)
   var label=Label.new();label.text=str(v.model.kit)+" / "+str(v.model.weapons[v.weapon_slot].id);label.position=v.position+Vector2(-170,110);root.add_child(label)
  await process_frame;await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/rgm-equipment-fixed.png")
 print("RGM EQUIPMENT configurations=",configurations," checks=",checks," failures=",failures)
 quit(1 if failures else 0)
