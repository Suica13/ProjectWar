extends SceneTree
var failures := 0
func _initialize(): call_deferred("run")
func check(ok: bool, title: String):
 print("PASS: " if ok else "FAIL: ", title)
 if not ok: failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var actor=world.player;var system=world.projectile_system
 actor.configure(session.default_config("RX_75R"))
 var weapon:Dictionary={}
 for candidate in actor.model.weapons:
  if candidate.get("category","")=="cannon" and not candidate.has("mortar"):weapon=candidate.duplicate(true);break
 check(not weapon.is_empty(),"real cannon data available")
 var origin=Vector2(3000,3000)
 for bearing in [-2.0,-0.6,0.4,1.7]:
  weapon.runtime_ground_target=origin+Vector2.from_angle(bearing)*500
  for shot in range(4):
   system.fire(actor,origin,Vector2.from_angle(bearing+0.25),weapon)
   var projectile=system.active.back()
   var flight:Vector2=projectile.start.direction_to(projectile.destination)
   check(projectile.direction.is_equal_approx(flight),"cannon heading follows resolved path")
   check(absf(angle_difference(system.visual_angle(projectile)-PI/2,flight.angle()))<0.0001,"shell texture points along travel")
   system.active.erase(projectile);system.pool.append(projectile)
 var flashes:Array[Vector2]=[]
 var profiles:Array[int]=[]
 world.visual_effect.connect(func(_id,point,_angle,attachment):
  if attachment.has("shell_flash"):
   flashes.append(point)
   profiles.append(attachment.shell_flash))
 for indirect in [false,true]:
  for angle in [0.0,-PI/2,2.37]:
   actor.configure(session.default_config("RX_77_2","kit_2"))
   actor.set_deployment_pending(false)
   actor.entry_remaining=0
   actor.position=Vector2(4000,3000)
   actor.facing=angle+PI/2 if indirect else angle
   actor.visual.rotation=actor.facing
   actor.order_target=actor.position+Vector2.from_angle(angle)*1000
   var slot=actor.weapon_ids.find("Common_MortarDouble" if indirect else "Common_DoubleCannon")
   system.active.clear()
   flashes.clear()
   profiles.clear()
   if indirect:
    actor.slot=slot
    check(actor.arsenal.request_artillery(slot,actor.order_target),"Guncannon requests mortar while turning")
    check(system.active.is_empty() and actor.arsenal.weapon_ready[slot]==0,"no discharge before facing target")
    actor.arsenal.step(0.016)
    check(system.active.is_empty() and absf(angle_difference(actor.facing,angle))<PI/2,"gradual turn toward target")
    for tick in 180:
     if actor.arsenal.aiming_artillery<0:break
     actor.arsenal.step(1.0/60)
   else:
    check(actor.arsenal.trigger(slot),"Guncannon fires shoulder cannon")
    actor.arsenal.step(0.36)
   for pair in range(3 if indirect else 1):
    if pair>0:actor.arsenal.step(1.25)
    var end=(pair+1)*2
    check(system.active.size()==end and flashes.size()==end,"both Guncannon barrels discharge")
    if system.active.size()!=end or flashes.size()!=end:break
    var sprite=actor.visual.sprites.RX_77_2_Cannon
    check(absf(angle_difference(actor.visual.rotation,angle))<0.001,"launch uses current hull orientation")
    for i in range(end-2,end):
     var shot=system.active[i]
     check(profiles[i]==(system.BeamBatch.MORTAR_FLASH if indirect else 3),"separate shoulder and mortar gas profiles")
     # Row 17 is a nearly transparent fringe. The solid barrel starts at row 18.
     var tip=sprite.to_global(Vector2(6 if i%2==0 else -6,-14))
     check((shot.start-Vector2.DOWN*actor.elevation).distance_to(tip)<0.01,"Guncannon launch at physical muzzle")
     check(system.visual_position(shot).distance_to(tip)<0.01 and shot.weapon.projectile.get("clipAtMuzzle",false),"Guncannon shell starts at muzzle without overlap")
     check(flashes[i].distance_to(tip)<0.01,"Guncannon flash at muzzle")
 for kit in ["machine_gun","big_gun"]:
  for indirect in [false,true]:
   for angle in [0.0,PI,1.13,-2.34]:
    actor.configure(session.default_config("MS_06K",kit))
    actor.set_deployment_pending(false)
    actor.entry_remaining=0
    actor.position=Vector2(4000,3000)
    actor.facing=angle
    actor.visual.rotation=angle
    actor.order_target=actor.position+Vector2.from_angle(angle)*1250
    var slot=actor.model.main_slots[2] if indirect else actor.secondary_slot
    if indirect:actor.slot=slot
    actor.visual.weapon_slot=actor.slot
    system.active.clear()
    flashes.clear()
    check(actor.arsenal.trigger(slot),"Zaku Cannon "+kit+" trigger")
    if not indirect:
     actor.visual.advance_animation(0.6)
     actor.arsenal.step(0.6)
    check(system.active.size()==1 and flashes.size()==1,"one shell and flash")
    if system.active.is_empty() or flashes.is_empty():continue
    var shell=system.active[0]
    var barrel=actor.visual.sprites.MS_06K_Cannon
    var tip=barrel.to_global(Vector2(1,-21))
    check(system.visual_position(shell).distance_to(tip)<0.01 and flashes[0].distance_to(tip)<0.01,"flash and shell start together at bore")
    if not indirect:
     var axis:Vector2=-barrel.global_transform.y.normalized()
     check(shell.weapon.projectile.get("clipAtMuzzle",false) and axis.dot(shell.direction)>0.98,"direct shot clears barrel forwards")
     system.step(0.05)
     check((system.visual_position(shell)-tip).dot(axis)>50,"shell travels ahead of the gun")
 # The stopping variant channels for longer than its windup. Both motors
 # must use this shot's facing, never the map origin or a previous mortar target.
 for native in [false,true]:
  if native and actor.motor.native_kernel==null:continue
  for stale in [Vector2.ZERO,Vector2(2400,3000)]:
   actor.configure(session.default_config("MS_06K","machine_gun"))
   actor.set_deployment_pending(false)
   actor.motor.use_native=native
   actor.entry_remaining=0
   actor.position=Vector2(4000,3000)
   actor.velocity=Vector2.ZERO
   actor.order_move=Vector2.ZERO
   actor.facing=0
   actor.visual.rotation=0
   actor.order_aim=Vector2.RIGHT
   actor.order_target=actor.position+Vector2.RIGHT*1250
   actor.arsenal.channel_target=stale
   system.active.clear()
   check(actor.arsenal.trigger(actor.secondary_slot),"stopping cannon starts windup")
   for tick in 115:
    actor.motor.step(1.0/60)
    actor.visual.rotation=actor.facing
    actor.arsenal.step(1.0/60)
   var backend="C# " if native else "GDScript "
   check(system.active.size()==1 and system.active[0].direction.x>0.98,backend+"stopping cannon fires forward after motor ticks")
   check(absf(angle_difference(actor.facing,0))<0.01,backend+"heading held after firing")
 # Space retains the launch plane, even for smoke after impact.
 actor.arsenal.interrupt_artillery()
 actor.in_space=true
 actor.elevation=8
 system.active.clear()
 var origin_space=Vector2(4000,3000)
 var round_spec=actor.weapon_data(actor.model.main_slots[2]).duplicate(true)
 round_spec.runtime_ground_target=origin_space+Vector2(1300,0)
 round_spec.mortar.radius=0
 world.render_rect=Rect2(3600,2500,2400,1200)
 session.settings.particles=true
 system.fire(actor,origin_space,Vector2.RIGHT,round_spec)
 var flat=system.active[0]
 system.step(flat.flight*0.5)
 world.elapsed+=0.1
 check(flat.direction.is_equal_approx(Vector2.RIGHT) and is_equal_approx(flat.elevation,8.0) and is_equal_approx(system.visual_position(flat).y,2992.0),"space mortar flies straight")
 if system.mortar_layer!=null:
  for i in 3:await process_frame
  check(system.mortar_layer.z_index>400 and system.mortar_layer.z_index<actor.plate.z_index and system.airborne_mortars.has(flat),"round and smoke above combat but below nameplates")
 system.step(flat.life+0.001)
 check(not system.fading_smoke.is_empty() and system.fading_smoke.back().in_space and is_equal_approx(system._mortar_height(system.fading_smoke.back(),flat.flight*0.8),8.0),"space smoke retains flat path")
 world.queue_free();await process_frame;await process_frame
 print("CANNON HEADING failures=",failures);quit(failures)
