extends SceneTree
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(value,title):
 checks+=1
 print("PASS: " if value else "FAIL: ",title)
 if not value:failures+=1
func check_held_pose(actor):
 # Use an independent visual to keep synthetic layers out of the catalog.
 var v = load("res://scripts/gm_visual.gd").new()
 v.actor = actor
 v.model = actor.model.duplicate()
 v.model.unit = actor.model.unit.duplicate()
 var probe = {"bone":"Body","name":"Track","texture":actor.visual.active_layers[0].texture,
  "frames":4,"frameFps":4,"frameWhileMoving":true,"order":0,"requiredParts":["probe"]}
 var moving_only = probe.duplicate()
 moving_only.name = "MovingOnly"
 moving_only.visibleWhen = {"moving":true}
 v.model.unit.layers = [probe, moving_only]
 root.add_child(v)
 v.build_model()
 var rest := {}
 v.current_pose = rest
 v.moving = true
 v.clock = 0.0
 v.apply_pose()
 var sprite: Sprite2D = v.sprites.Track
 var original := sprite.transform
 v.clock = 0.5
 v.apply_pose()
 check(sprite.frame==2 and v.sprites.MovingOnly.visible,"held poses still advance independent frames")
 v.current_pose = {"Body":{"x":4.0,"dir":15.0}}
 v.apply_layer_transform(probe,sprite)
 check(sprite.transform!=original,"one-layer physics query uses current pose")
 v.current_pose = rest
 v.apply_pose()
 check(sprite.transform==original,"render restores a held pose after a one-layer query")
 v.moving = false
 v.apply_pose()
 check(sprite.frame==0 and not v.sprites.MovingOnly.visible,"movement rules invalidate held layers")
 actor.broken_parts.probe = true
 v.apply_pose()
 check(not sprite.visible,"part damage invalidates held layers")
 actor.broken_parts.erase("probe")
 v.free()

func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 session.unit_experience["RGM_79"]=2000 # Unlock the alternate kits exercised below.
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 var a=w.player
 for kit in ["machine_gun","bazooka"]:
  a.configure({"unit":"RGM_79","kit":kit,"enabled":true})
  var index=3 if kit=="machine_gun" else 4
  a.visual.weapon_slot=index;a.visual.update_pose(0)
  var name="EF_90mmMG" if kit=="machine_gun" else "EF_HypeBazooka"
  check(a.visual.sprites[name].visible,kit+" held model visible")
  check(not a.visual.sprites[name+"_NotUsing"].visible,kit+" back mount hidden while held")
  a.visual.weapon_slot=int(a.model.main_slots[0]);a.visual.attack_clip="Common_Melee_A";a.visual.update_pose(0)
  check(a.visual.sprites[name+"_NotUsing"].visible,kit+" back mount restored with melee drawn")
 check(not a.visual.layer_visible({"name":"probe","visibleWhen":{"weaponDisplayIndex":{"not":0.0}}},{"weaponDisplayIndex":0}),"JSON float exclusions match integer display index")
 check(a.visual.layer_visible({"name":"probe","visibleWhen":{"weaponDisplayIndex":{"not":1.0}}},{"weaponDisplayIndex":0}),"different numeric exclusions remain visible")
 a.visual.attack_clip="";a.visual.moving=true
 var before=a.visual.clock;a.visual.update_pose(1.0/60,false)
 check(a.visual.clock>before,"simulation pose advances without sprite submission")
 a.visual.apply_pose()
 check(a.visual.layers.all(func(layer):return not layer.get("hidden",false)) and a.visual.sprites.size()==a.visual.layers.size(),"inactive equipment excluded from render traversal")
 var shadow=w.get_children().filter(func(n):return n.get_script()==load("res://scripts/components/unit_shadows.gd"))
 check(shadow.size()==1,"one shared low-resolution shadow mask for the battle")
 check(w.city.z_index<shadow[0].z_index,"projected silhouettes render above terrain")
 a.configure({"unit":"RGM_79","kit":"machine_gun","enabled":true})
 a.visual.clock=1.37;a.visual.attack_clip=""
 for mode in ["idle","walk","boost","guard"]:
  a.visual.moving=mode in ["walk","boost"];a.visual.boosting=mode=="boost";a.visual.guarding=mode=="guard"
  a.arsenal.switch_remaining=0;a.visual.update_pose(0,false)
  var base=a.visual.current_pose.duplicate(true)
  a.arsenal.switch_remaining=float(a.weapon_data().tuning.get("switchTime",.2))*.5
  a.visual.update_pose(0,false)
  var stable=true
  for bone in ["Head","Eye","Body","Pelvis","LeftFoot","RightFoot","LeftArm"]:
   if a.visual.current_pose.get(bone,{})!=base.get(bone,{}): stable=false
  check(stable,mode+" switch preserves live head body and locomotion pose")
  check(a.visual.current_pose.get("RightArm",{})!=base.get("RightArm",{}),mode+" switch adds draw gesture")
  check(a.visual.switch_pose(base,0)==base and a.visual.switch_pose(base,1)==base,mode+" switch starts and ends at live pose")
 check(is_equal_approx(a.visual.clock,1.37),"switch pose does not restart animation clock")
 check_held_pose(a)
 var atlas=load("res://scripts/rendering/unit_texture_atlas.gd")
 atlas.prepare(w.actors)
 var trails=load("res://scripts/components/blade_trails.gd").new()
 var atlas_checks=0
 for file in atlas.regions:
  var original=Sprite2D.new();original.texture=load(file)
  var packed=Sprite2D.new();packed.texture=atlas.regions[file]
  trails.blade_cache.clear()
  var expected=trails.bounds(original)
  trails.blade_cache.clear()
  check(trails.bounds(packed)==expected,"atlas preserves blade bounds: "+file.get_file())
  atlas_checks+=1;original.free();packed.free()
 check(atlas_checks>1,"multiple distinct atlas regions tested")
 var scans_before:int=trails.runtime_scans
 trails.blade_cache.clear()
 var baked_sprite:=Sprite2D.new();baked_sprite.texture=load("res://assets/shared/equipment/Common_ArmBeamSaber.png")
 baked_sprite.hframes=5;baked_sprite.frame=1
 if baked_sprite.texture!=null:
  trails.bounds(baked_sprite)
  check(trails.runtime_scans==scans_before,"authored beam blade bounds avoid runtime image readback")
 baked_sprite.free()
 trails.free()
 print("CHECKS ",checks," FAILURES ",failures)
 quit(1 if failures else 0)
