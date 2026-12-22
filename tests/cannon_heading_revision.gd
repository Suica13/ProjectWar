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
 world.visual_effect.connect(func(_id,point,_angle,attachment):
  if attachment.has("shell_flash"):flashes.append(point))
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
     # Row 17 is a nearly transparent fringe. The solid barrel starts at row 18.
     var tip=sprite.to_global(Vector2(6 if i%2==0 else -6,-14))
     check((shot.start-Vector2.DOWN*actor.elevation).distance_to(tip)<0.01,"Guncannon launch at physical muzzle")
     check(system.visual_position(shot).distance_to(tip)<0.01 and shot.weapon.projectile.get("clipAtMuzzle",false),"Guncannon shell starts at muzzle without overlap")
     check(flashes[i].distance_to(tip)<0.01,"Guncannon flash at muzzle")
 world.queue_free();await process_frame;await process_frame
 print("CANNON HEADING failures=",failures);quit(failures)
