extends SceneTree
var failures := 0
var checks := 0
func _initialize(): call_deferred("run")
func check(ok: bool, label: String):
 checks += 1
 if not ok: failures += 1; print("FAIL: ",label)
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 var a=w.player;var b=w.actors[1]
 check(a.motor.native_kernel!=null,"native kernel loaded")
 for unit in ["RGM_79","MS_09","Type61","FF_B2"]:
  for actor in [a,b]:
   actor.configure(session.default_config(unit));actor.collision_layer=0;actor.collision_mask=0;actor.position=Vector2(4000,3000);actor.velocity=Vector2.ZERO;actor.facing=0
   actor.motor.boost_held=false;actor.motor.boost_age=0;actor.motor.boost_cooldown=0;actor.motor.foot_clock=0
  b.motor.use_native=false
  var max_position:=0.0;var max_velocity:=0.0;var max_angle:=0.0
  for frame in range(1200):
   for actor in [a,b]:
    actor.order_move=Vector2.from_angle(frame*0.013) if frame%150<110 else Vector2.ZERO
    actor.order_aim=Vector2.from_angle(frame*0.021);actor.order_boost=frame%120<60;actor.order_guard=frame%180>150
    actor.stun_remaining=0.2 if frame%300>260 else 0.0
    actor.in_space=frame>=300 and frame<600;actor.submerged=frame>=600 and frame<800;actor.terrain_kind="forest" if frame>=800 else "ground"
    actor.abilities.flying=frame>=1000;actor.abilities.active={"type":"overboost","speedMultiplier":1.3,"boostConsumptionMultiplier":0.7} if frame>=900 and frame<1050 else {}
    actor.burn_remaining=1.0 if frame%200<50 else 0.0
    actor.abilities.evasion=0.1 if frame%400>380 else 0.0;actor.abilities.evade_direction=Vector2.LEFT
    if frame%400==375: actor.knockback=Vector2(130,-80)
    actor.arsenal.channel_remaining=0.1 if frame%500>480 else 0.0;actor.arsenal.channel_target=Vector2(3500,3500)
    actor.motor.step(1.0/60)
   max_position=maxf(max_position,a.position.distance_to(b.position));max_velocity=maxf(max_velocity,a.velocity.distance_to(b.velocity));max_angle=maxf(max_angle,absf(angle_difference(a.facing,b.facing)))
   check(absf(a.boost_heat-b.boost_heat)<0.001 and a.boosting==b.boosting and a.guarding==b.guarding and a.boost_exhausted==b.boost_exhausted,unit+" state "+str(frame))
  check(max_position<0.2 and max_velocity<0.02 and max_angle<0.0001,unit+" trajectory")
  print(unit," position_error=",max_position," velocity_error=",max_velocity," angle_error=",max_angle)
 print("NATIVE PARITY ",checks," checks, ",failures," failures")
 w.queue_free();await process_frame;quit(1 if failures else 0)
