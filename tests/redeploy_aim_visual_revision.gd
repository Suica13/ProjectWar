extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 create_timer(25).timeout.connect(func():quit(2))
 root.size=Vector2i(1280,720)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false)
 var w=screen.world;w.set_physics_process(false);w.ai_enabled=false
 var a=w.player
 a.slot=int(a.model.main_slots[0]);a.restore()
 check(a.slot==int(a.model.main_slots[1]) and a.visual.weapon_slot==a.slot,"same-unit redeploy selects weapon key 2")
 var reference_cd=a.arsenal.plans[a.secondary_slot].cooldown
 for id in ["RX_79_G","RX_79_G_WithBackpack"]:
  for variant in root.get_node("Catalog").definition(id).data.variants:
   a.configure(session.default_config(id,variant.id))
   check(not a.weapon_ids.has("Common_Grenade_A"),id+" "+variant.id+" has no grenade")
   var gun=a.secondary_slot
   check(a.weapon_ids[gun]=="Common_SingleVulcan_RX_79_G" and is_equal_approx(a.arsenal.plans[gun].cooldown,reference_cd),"chest gun matches head vulcan cooldown")
   a.order_secondary=true
   var fired=[0]
   var on_shot=func(_actor,_origin,_direction,weapon):
    if weapon.id=="Common_SingleVulcan_RX_79_G":fired[0]+=1
   a.fired.connect(on_shot)
   for tick in 121:a.arsenal.step(1.0/60.0)
   a.fired.disconnect(on_shot);a.order_secondary=false
   check(fired[0]==9,"held secondary fires one nine-shot salvo")
 a.configure(session.default_config("MSM_03"));w.camera.position=a.position
 w.projectiles.clear();w.effects.clear()
 check(a.arsenal.trigger(a.secondary_slot),"chest diffusion beam fires")
 a.arsenal.step(1.0/60)
 check(w.projectiles.size()==8 and w.projectiles.all(func(p):return p.bolt_tint.a>0 and p.bolt_scale==Vector2(1.0,0.75)),"all eight pellets use beam gun visuals")
 check(w.effects.any(func(fx):return fx.attachment.has("bolt_tint")),"beam muzzle flash emitted")
 if not w.projectiles.is_empty():
  var shot=w.projectiles[0]
  w.projectile_system.play_impact(shot,shot.weapon,w.actors[1])
  check(w.effects.back().attachment.has("beam_end"),"beam drains at impact")
 for kit in ["machine_gun","bazooka","beam_rifle","cannon","missile_launcher"]:
  a.configure(session.default_config("RX_79_G",kit))
  check(a.abilities.try_evade(),"ground Gundam can evade with "+kit)
 a.configure(session.default_config("RX_79_G_WithBackpack"))
 check(not a.abilities.has_passive("emergency_evasion"),"backpack variant keeps its own skills")
 a.configure(session.default_config("RGM_79","machine_gun"))
 a.model=a.model.duplicate(true)
 var only:int=a.model.main_slots[0]
 var other:int=a.model.main_slots[1]
 a.model.main_slots=[only];a.restore()
 check(a.slot==only and a.visual.weapon_slot==only,"single primary falls back to its actual library index")
 a.model.main_slots=[only,other];a.model.weapons[other].disabled=true;a.restore()
 check(a.slot==only and a.visual.weapon_slot==only,"disabled second primary falls back to first")
 for spec in [["MS_06J","magella_cannon","ZN_MagellaCannon",Vector2(0.5,-27)],["RFF_06","kit_1","EF_RFF_06_Cannon",Vector2(0,-51.5)],["RX_79_G","cannon","EF_180mmCannon",Vector2(-0.5,-28)]]:
  a.configure(session.default_config(spec[0],spec[1]))
  a.slot=int(a.model.main_slots[1]);a.visual.weapon_slot=a.slot
  var weapon:Dictionary=a.weapon_data(a.slot)
  var mount:Dictionary=weapon.muzzle.mounts[0] if weapon.muzzle.has("mounts") else weapon.muzzle
  var layer:String=a.visual.muzzle_layer(weapon,mount)
  check(weapon.id==spec[2] and a.visual.sprites.has(layer),"active cannon layer "+spec[2])
  if a.visual.sprites.has(layer):
   for angle in [0.0,1.75]:
    a.facing=angle
    var origin:Vector2=a.shot_origin(weapon.id)-Vector2(0,a.elevation)
    check(origin.distance_to(a.visual.sprites[layer].to_global(spec[3]))<0.01,"rotated barrel tip "+spec[2])
 a.facing=0
 a.configure(session.default_config("MS_09D"))
 var slot:int=-1
 for i in range(a.model.weapons.size()):
  if a.model.weapons[i].id=="ZN_Panzerfaust":slot=i;break
 check(slot>=0,"Panzerfaust test loadout exists")
 if slot>=0:
  var loaded={"name":"ammo_probe","ammoWeapon":"ZN_Panzerfaust","ammoState":"loaded"}
  var empty=loaded.duplicate();empty.ammoState="empty"
  a.ammo[slot]=1;a.arsenal.reloads[slot]=0
  check(a.visual.layer_visible(loaded) and not a.visual.layer_visible(empty),"loaded warhead visible")
  a.ammo[slot]=0;a.arsenal.reloads[slot]=1
  check(not a.visual.layer_visible(loaded) and a.visual.layer_visible(empty),"fired warhead hidden while reloading")
  a.ammo[slot]=1
  check(a.visual.layer_visible(loaded),"reload animation alone does not hide an unfired warhead")
  a.arsenal.reloads[slot]=0
  check(a.visual.layer_visible(loaded),"warhead returns on reload completion")
 a.visual.weapon_slot=slot
 a.stun_remaining=0;a.guarding=false;a.arsenal.switch_remaining=0;a.arsenal.weapon_ready[slot]=0;a.arsenal.reloads[slot]=0;a.ammo[slot]=1
 a.arsenal.trigger(slot)
 a.visual.apply_pose()
 check(a.ammo[slot]==1 and a.visual.sprites.ZN_Panzerfaust.visible,"trigger and windup retain warhead until projectile emission")
 a.arsenal._emit(slot,a.weapon_data(slot).duplicate(true));a.visual.apply_pose()
 check(a.ammo[slot]==0 and not a.visual.sprites.ZN_Panzerfaust.visible,"actual projectile emission hides warhead")
 a.arsenal.jobs.clear()
 a.ammo[slot]=0;a.arsenal.reloads[slot]=1;a.visual.apply_pose()
 check(not a.visual.sprites.ZN_Panzerfaust.visible and a.visual.sprites.ZN_Panzerfaust_Used.visible,"actual model swaps warhead for empty tube")
 a.ammo[slot]=1;a.arsenal.reloads[slot]=0;a.visual.apply_pose()
 check(a.visual.sprites.ZN_Panzerfaust.visible and not a.visual.sprites.ZN_Panzerfaust_Used.visible,"actual model restores loaded art after reload")
 a.configure(session.default_config("MS_06F2"))
 for i in range(a.model.weapons.size()):
  if a.model.weapons[i].id=="ZN_Panzerfaust":slot=i;break
 a.slot=slot;a.visual.weapon_slot=slot
 a.arsenal.trigger(slot);a.visual.apply_pose()
 check(a.visual.sprites.ZN_Panzerfaust.visible and not a.visual.sprites.ZN_Panzerfaust_NotUsing.visible,"F2 keeps loaded weapon in hand throughout windup")
 a.arsenal._emit(slot,a.weapon_data(slot).duplicate(true));a.visual.apply_pose()
 check(a.visual.sprites.ZN_Panzerfaust_Unloaded.visible and not a.visual.sprites.ZN_Panzerfaust_NotUsing_Unloaded.visible,"F2 keeps empty tube in hand after emission")
 a.arsenal.jobs.clear();a.visual.attack_clip="";a.visual.apply_pose()
 check(a.visual.sprites.ZN_Panzerfaust_Unloaded.visible,"F2 keeps empty tube in hand after animation")
 a.visual.weapon_slot=int(a.model.main_slots[1]);a.visual.apply_pose()
 check(not a.visual.sprites.ZN_Panzerfaust_Unloaded.visible and a.visual.sprites.ZN_Panzerfaust_NotUsing_Unloaded.visible,"F2 holsters only after switching weapons")
 check(screen.hud.get_node("Vitals/Thruster").step==0,"fuel bar allows fractional levels")
 for unit_id in ["RGM_79","MS_06F2","MS_09"]:
  for native in [false,true]:
   a.configure(session.default_config(unit_id));a.motor.use_native=native
   a.entry_remaining=0;a.stun_remaining=0;a.order_move=Vector2.RIGHT;a.order_boost=true
   a.boosting=true;a.motor.boost_held=true;a.boost_heat=a.motor.boost_capacity-25
   var smooth:=true
   var previous:=25.0
   for frame in range(180):
    a.awaiting_deployment=false;a.tick(1.0/60);screen._update_ring(a)
    var remaining:float=a.motor.boost_capacity-a.boost_heat
    if previous-remaining>0.5 or absf(screen.ring_remaining.y*a.motor.boost_capacity-remaining)>0.5 or screen.hud.get_node("Vitals/Thruster").value!=screen.ring_remaining.y:smooth=false
    if a.boost_exhausted:
     if previous>0.5:smooth=false
     break
    previous=remaining
   check(smooth and a.boost_exhausted,unit_id+" continuous last 25 fuel, native="+str(native))
 var net=load("res://scripts/network/online_battle.gd").new();net.authority=true
 net._authority_visual_effect("swing",Vector2.ZERO,0,{"actor":a.actor_id,"offset":Vector2(80,0)})
 check(net.events[0].size()==6 and net.events[0][5].actor==a.actor_id,"network effect packet preserves attachment")
 net.free()
 var effect={"position":Vector2.ZERO,"angle":0.0,"attachment":{"actor":a.actor_id,"offset":Vector2(80,0)}}
 a.position=Vector2(3000,2000);a.visual.position=Vector2(0,-25);a.facing=PI/2
 var pose:Transform2D=w.combat_fx.effect_pose(effect)
 check(pose.origin.distance_to(Vector2(3000,2055))<0.01 and is_equal_approx(pose.get_rotation(),PI/2),"melee effect follows movement rotation and elevation")
 var bg=w.get_children().filter(func(n):return n.get_script()==load("res://scripts/maps/outside_backdrop.gd"))[0]
 check(bg.z_index<w.city.z_index and bg.get_child_count()==0,"solid exterior is below terrain with no silhouette")
 screen.deploying=false;screen.intro_remaining=0;w.suspended=false;screen.deployment.hide()
 var pad=root.get_node("Gamepad");pad.active=true;pad.axes={JOY_AXIS_RIGHT_X:1.0,JOY_AXIS_RIGHT_Y:0.0}
 for i in range(60):screen._update_stick_aim(1.0/60)
 var far:float=screen.stick_aim_offset.length()
 check(far>650,"held gamepad stick moves aim beyond old fixed circle")
 pad.axes.clear();screen._update_stick_aim(0.1)
 check(screen.stick_aim_offset.length()<far and screen.stick_aim_offset.length()>screen.STICK_AIM_NEAR,"released stick returns gradually")
 pad.active=false;screen.touch_mode=true;screen.touches={0:{"zone":"aim","origin":Vector2.ZERO,"position":Vector2(200,0)}}
 for i in range(60):screen._update_stick_aim(1.0/60)
 check(screen.stick_aim_offset.length()>far,"touch stick also extends aim distance")
 for zoomed in [false,true]:
  screen.scoped=zoomed
  screen.touches={0:{"zone":"aim","origin":Vector2.ZERO,"position":Vector2(0,200)}}
  screen._update_stick_aim(0.1)
  check(screen.stick_aim_offset.y>0,"touch drag moves the reticle including scoped aim")
  var offset:Vector2=screen.stick_aim_offset
  screen.touches.clear()
  screen._update_stick_aim(0.25)
  a.facing=1.1
  a.position+=Vector2(60,-25)
  for tick in 120:screen._update_stick_aim(1.0/60)
  check(screen._aim_world_position().distance_to(a.position+offset)<0.01,"touch reticle keeps relative offset while moving, scoped="+str(zoomed))
  screen._clear_inputs()
  check(screen.stick_aim_offset==offset,"clearing held buttons preserves touch aim")
 screen.scoped=false;screen.touch_mode=false
 a.configure(session.default_config("RGM_79"));screen.first_deployment=false;screen.deploying=true;screen.spectating=false;a.hp=0
 screen.ui_clock=1;screen._process(0.1)
 check(screen.weapon_bar.visible and screen.hud.get_node("Vitals").visible,"dead unit instruments remain visible during redeployment")
 a.slot=int(a.model.main_slots[1])
 screen._update_instruments(0.01)
 check(screen.primary_card.picture.texture!=null and screen.primary_card.ammo_label.text.contains("/"),"weapon icon with numeric ammo")
 for i in range(5):await process_frame
 if DisplayServer.get_name()!="headless":
  await RenderingServer.frame_post_draw
  root.get_texture().get_image().save_png("res://artifacts/verification/dead-compact-hud.png")
 session.save_path="user://test_redeploy_result.json"
 session.unit_experience.clear()
 w.gauge=[100,0];w.finish_match()
 w.match_finished.emit(session.last_result)
 check(session.unit_experience.get("RGM_79",0)==2000,"two GM slots earn 2000 once even on duplicate victory results")
 screen.queue_free();await process_frame;await process_frame
 print("REDEPLOY AIM VISUAL failures=",failures);quit(failures)
