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
 var stationary = v.active_layers
 v.moving = true
 v.apply_pose()
 v.moving = false
 v.apply_pose()
 check(is_same(stationary,v.active_layers) and not v.sprites.MovingOnly.visible,"return to stationary reuses the resolved draw list")
 actor.broken_parts.probe = true
 v.apply_pose()
 check(not sprite.visible,"part damage invalidates held layers")
 v.moving = true
 v.apply_pose()
 check(not sprite.visible and not v.sprites.MovingOnly.visible,"damage also invalidates cached movement variants")
 actor.broken_parts.erase("probe")
 v.apply_pose()
 check(sprite.visible and v.sprites.MovingOnly.visible,"restored parts return on the same pose")
 v.free()

func check_baked_motion(v):
 var rig=v.battle_rig
 var before=v.current_pose
 var sample=v.last_sample
 var clock=v.clock
 check(v.warm_clip("OnMovingWalk",Time.get_ticks_usec()+1000000),"walk pre-bake completes")
 check(v.warm_loadout(Time.get_ticks_usec()+1000000),"weapon tracks warm within budget")
 check(is_same(before,v.current_pose) and sample==v.last_sample and clock==v.clock,"pre-baking leaves active actor state intact")
 v.pose_for("OnMovingWalk",0.25)
 var count=rig.baked.size()
 var walk=v._baked(v.last_sample)
 check(rig.baked.size()==count and walk==v._baked(v.last_sample),"pre-baked frame reused")
 v.pose_for("Common_Shoot_A",0.12,false)
 var upper=v._baked(v.last_sample)
 var combined=upper.pose.duplicate()
 for id in rig.LEGS: combined[id]=walk.pose[id]
 var result=rig.combine_legs(combined,upper,walk)
 check(result!=null and result.values==rig.solve(combined,true,hash(combined)).values,"moving shot matches full skeleton solve")
 var library=load("res://scripts/core/unit_rig.gd")
 var socket_rig=library.compile_battle({"LeftFoot":{},"ExtraSocket":{"parent":"LeftFoot","x":2},"Child":{"parent":"ExtraSocket","y":3}})
 var top=socket_rig.solve(upper.pose,true,hash(upper.pose))
 var bottom=socket_rig.solve(walk.pose,true,hash(walk.pose))
 var mixed=socket_rig.combine_legs(combined,top,bottom)
 check(mixed!=null and mixed.values==socket_rig.solve(combined,true,hash(combined)).values,"nested sockets inherit the overridden leg transform")
 var keyed=combined.duplicate()
 keyed.ExtraSocket={"dir":25}
 check(socket_rig.combine_legs(keyed,top,bottom)==null,"independently keyed sockets need full solver")
 var local=rig.solve(upper.pose,false,hash(upper.pose))
 check(rig.combine_legs(combined,local,walk)==null,"local-space tracks use full solver")
 var bounded=library.compile_battle({"Tiny":{}})
 for i in bounded.BAKED_LIMIT+4:
  var key_pose={"Tiny":{"x":i}}
  bounded.bake(key_pose,true,i)
 check(bounded.baked.size()==bounded.BAKED_LIMIT and not bounded.baked.has(0),"pre-bake cache evicts oldest frames")

func check_combat_updates():
 var sampler=load("res://scripts/core/pose_sampler.gd")
 var steps=[[0,0],[1,2],[1,4],[2,8]]
 check(sampler.sample_curve(steps,1.0)==2.0 and sampler.sample_curve(steps,1.5)==6.0,"first endpoint wins at repeated curve times")
 check(sampler.sample_curve([[0,1,null,null],[1,2,null,null]],0.8)==1.0,"stepped keys hold their value")
 check(sampler.sample_curve([[0,3]],2.0)==3.0 and sampler.sample_curve(steps,3.0)==8.0,"short clips hold the final sample")
 var items=[{"life":0.1},{"life":0.5,"id":1},{"life":0.25},{"life":1.0,"id":2}]
 var world=load("res://scripts/battle_world.gd")
 world.advance_lifetimes(items,0.25)
 check(items==[{"life":0.25,"id":1},{"life":0.75,"id":2}],"batched effect expiry preserves alpha draw order")
 world.advance_lifetimes(items,1.0)
 check(items.is_empty(),"all expired trails retire")

func check_loading(world):
 var before=world.player.arsenal.snapshot_columns()
 var hp=world.player.hp
 var clock=world.elapsed
 var random_state=world.projectile_system.rng.state
 var total=0.0
 for iteration in 500:
  var ratio=world.prepare_deployment(1000)
  check(ratio>=total and ratio<=1.0,"loading is monotone")
  total=ratio
  if ratio==1.0:break
 check(total==1.0 and world.prepare_deployment()==1.0,"one finite preparation pass")
 check(world.projectile_system.pool.size()==mini(world.actors.size()*2,160),"roster-sized pool before deployment")
 check(world.elapsed==clock and world.player.hp==hp and world.projectile_system.rng.state==random_state,"warmup leaves simulation untouched")
 check(before==world.player.arsenal.snapshot_columns(),"warmup leaves weapon snapshot untouched")
 var art=load("res://scripts/rendering/battle_art.gd")
 var models={}
 var configs={}
 for id in ["MS_06V","MTank","FA_78_1","FA_78_3"]:
  var config=root.get_node("Session").default_config(id)
  var key=JSON.stringify(config)
  models[key]=root.get_node("Session").model(config)
  configs[key]=config
 var original=configs.duplicate(true)
 art._alternates(models,configs,false)
 for key in original:check(original[key]==configs[key],"no mutation of starting loadout")
 check(configs.values().any(func(c):return c.get("transformed",false)),"alternate armament in preload list")
 check(configs.values().any(func(c):return c.get("authored_form","")=="ejection"),"ejected turret in preload list")
 check(configs.values().any(func(c):return c.get("unit")=="FA_78_3" and c.get("authored_form","")=="armor_purge"),"purged hull in preload list")
 check(not configs.values().any(func(c):return c.get("unit")=="FA_78_1" and c.has("authored_form")),"fixed armor has no alternate hull")

func run():
 check_combat_updates()
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 session.unit_experience["RGM_79"]=2000 # Unlock the alternate kits exercised below.
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 check_loading(w)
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
 check_baked_motion(a.visual)
 a.visual.clock=1.37;a.visual.attack_clip=""
 for mode in ["idle","walk","boost","guard"]:
  a.visual.moving=mode in ["walk","boost"];a.visual.boosting=mode=="boost";a.visual.guarding=mode=="guard"
  a.arsenal.switch_remaining=0;a.visual.update_pose(0,false)
  # An input suspends idle breathing. Switching must preserve the rest
  # pose in that case, and the current locomotion phase in all other cases.
  var base=a.visual.current_pose.duplicate(true)
  if mode=="idle": base=a.visual.pose_for("Common_Idle",0.0).duplicate(true)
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
 var painted:=Image.create(40,6,false,Image.FORMAT_RGBA8)
 painted.fill(Color.TRANSPARENT)
 painted.fill_rect(Rect2i(9,0,1,5),Color.RED)
 painted.fill_rect(Rect2i(18,0,4,1),Color.BLUE)
 baked_sprite.texture=preload("res://scripts/network/unit_paints.gd").battle_texture("res://assets/shared/equipment/Common_ArmBeamSaber.png::test",painted)
 var red:Dictionary=trails.bounds(baked_sprite)
 baked_sprite.frame=2
 var blue:Dictionary=trails.bounds(baked_sprite)
 check(red.get("color")==Color.RED and blue.get("color")==Color.BLUE,"painted ribbon frames retain independent colors")
 baked_sprite.frame=3
 check(trails.bounds(baked_sprite).is_empty() and trails.runtime_scans==scans_before,"painted blank frame avoids GPU readback")
 baked_sprite.free()
 trails.free()
 print("CHECKS ",checks," FAILURES ",failures)
 quit(1 if failures else 0)
