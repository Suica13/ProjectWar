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
   var projectile:Dictionary=system.active.back()
   var flight:Vector2=projectile.start.direction_to(projectile.destination)
   check(projectile.direction.is_equal_approx(flight),"cannon heading follows resolved path")
   check(absf(angle_difference(system.visual_angle(projectile)-PI/2,flight.angle()))<0.0001,"shell texture points along travel")
   system.active.erase(projectile);system.pool.append(projectile)
 world.queue_free();await process_frame;await process_frame
 print("CANNON HEADING failures=",failures);quit(failures)
