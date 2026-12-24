extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 var a=w.player
 for native in [false,true]:
  for angle in [0.0,PI/2,PI,-PI/2]:
   a.configure(session.default_config("RGM_79"));a.set_deployment_pending(false);a.entry_remaining=0;a.collision_layer=0;a.collision_mask=0;a.position=Vector2(4000,3000);a.velocity=Vector2.ZERO;a.facing=angle
   a.motor.use_native=native;a.motor.boost_held=false;a.motor.boost_cooldown=0;a.boost_heat=0;a.boost_exhausted=false
   w._apply_command(a,{"boost":true,"move":Vector2.ZERO,"aim":Vector2.from_angle(angle)})
   a.motor.step(1.0/60)
   check(a.boosting and a.velocity.dot(Vector2.from_angle(angle))>0,"idle boost follows facing native=%s angle=%s"%[native,angle])
   check(a.order_move==Vector2.ZERO,"fallback leaves input unchanged")
  a.velocity=Vector2.ZERO;a.boost_heat=a.motor.boost_capacity;a.boost_exhausted=true;a.boosting=false;a.motor.boost_held=false
  a.motor.step(1.0/60)
  check(not a.boosting and a.velocity.is_zero_approx(),"exhaustion cannot become automatic walking")
  a.boost_heat=0;a.boost_exhausted=false;a.motor.boost_held=false;a.stun_remaining=1;a.velocity=Vector2.ZERO
  a.motor.step(1.0/60)
  check(not a.boosting and a.velocity.is_zero_approx(),"stun still blocks ordinary boost")
 w.queue_free();await process_frame;print("BOOST FACING failures=",failures);quit(failures)
