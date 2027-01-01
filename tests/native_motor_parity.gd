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
  var max_position:=0.0;var max_velocity:=0.0;var max_angle:=0.0
  for frame in range(1200):
   var prior_heat:float=a.boost_heat
   var prior_steps:int=a.motor.native_kernel.steps()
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
   check(a.motor.native_kernel.steps()==prior_steps+1,unit+" one step "+str(frame))
   check(a.boost_heat>=0 and a.boost_heat<=a.motor.boost_capacity,unit+" capacity "+str(frame))
   if frame%400==375:check(a.velocity==Vector2(130,-80),unit+" recoil precedence")
   if frame%400>380 and a.knockback.length_squared()<=1 and frame%400>=395:
    check(a.velocity.x<0 and a.velocity.y==0 and is_equal_approx(a.boost_heat,prior_heat),unit+" dodge heading and fuel")
   if frame%300>260:check(not a.boosting and not a.guarding,unit+" stun cancels defense and thrust")
   if frame>=900 and frame<1050:check(not a.boost_exhausted,unit+" unlimited system")
   max_position=maxf(max_position,a.position.distance_to(b.position));max_velocity=maxf(max_velocity,a.velocity.distance_to(b.velocity));max_angle=maxf(max_angle,absf(angle_difference(a.facing,b.facing)))
   check(absf(a.boost_heat-b.boost_heat)<0.001 and a.boosting==b.boosting and a.guarding==b.guarding and a.boost_exhausted==b.boost_exhausted,unit+" state "+str(frame))
  check(max_position<0.2 and max_velocity<0.02 and max_angle<0.0001,unit+" trajectory")
  print(unit," position_error=",max_position," velocity_error=",max_velocity," angle_error=",max_angle)
 for actor in [a,b]:
  actor.configure(session.default_config("RGM_79"));actor.set_deployment_pending(false)
  actor.position=Vector2(4000,3000);actor.velocity=Vector2.ZERO;actor.facing=0.0
  actor.stun_remaining=0;actor.entry_remaining=0;actor.abilities.evasion=0
  actor.order_boost=true;actor.order_move=Vector2.RIGHT;actor.order_guard=false
  actor.in_space=false;actor.submerged=false;actor.collision_mask=0
  var previous:=0.0
  var peak:=0.0
  var change:=0.0
  var lean:=0.0
  for frame in 108:
   actor.order_aim=Vector2.from_angle([0.0,3.13,-3.13,-0.15,1.9,-1.9][frame/18])
   var before:float=actor.facing
   actor.motor.step(1.0/60)
   actor.visual.update_pose(1.0/60)
   peak=maxf(peak,absf(angle_difference(before,actor.facing)))
   var yaw:=float(actor.visual.current_pose.get("Body",{}).get("dir",0))
   change=maxf(change,absf(yaw-previous))
   previous=yaw
   lean=maxf(lean,absf(actor.visual.strafe_weight))
  print("BOOST TURN actor=",actor.actor_id," peak degrees=",rad_to_deg(peak)," torso delta=",change," lean=",lean)
  check(peak>0 and peak<=maxf(actor.motor.turns[0],actor.motor.turns[1])/60.0+0.0001,"rapid aim honors turn speed")
  check(change<0.001 and lean>0.5,"lateral boost affects legs without adding yaw to torso")
  for boost in [false,true]:
   var sampled=[]
   for direction in [Vector2.RIGHT,Vector2.DOWN,Vector2.LEFT,Vector2.UP]:
    actor.facing=0;actor.order_aim=Vector2.DOWN
    actor.boosting=boost;actor.order_boost=boost;actor.motor.boost_held=boost
    actor.boost_heat=0;actor.boost_exhausted=false;actor.motor.boost_cooldown=0
    actor.velocity=Vector2.ZERO;actor.order_move=direction
    actor.motor.step(1.0/60)
    sampled.append(actor.facing)
    check(is_equal_approx(actor.facing,actor.motor.turns[int(boost)]/60.0),"turn ignores direction modifier "+str(direction))
   print("TURN actor=",actor.actor_id," boost=",boost," front/right/back/left ",sampled)
 # Contact-specific stages have no compiled weapon slot. Use the authored
 # sideways motion, and never inherit the normal blade's boost multiplier.
 a.configure(session.default_config("RGM_79"))
 a.collision_mask=0;a.velocity=Vector2.ZERO;a.facing=0;a.in_space=false
 a.order_boost=false;a.boosting=false;a.order_move=Vector2.ZERO;a.order_aim=Vector2.RIGHT
 a.arsenal.combo=0;a.arsenal.combo_slot=0;a.arsenal.combo_age=0.1
 a.arsenal.melee_payload={"boost_lunge":true}
 a.arsenal.special_stage={"additionalMovementBaseDistance":1.0,"additionalMovementDirection":90.0,"additionalMovementEnd":0.4}
 a.motor.step(0.1)
 check(a.velocity.is_equal_approx(Vector2.DOWN*(26.0/0.4)*(1.0-exp(-0.1/0.32))),"live finisher direction and inertia")
 a.velocity=Vector2.ZERO;a.arsenal.combo_age=0.4
 a.motor.step(0.1)
 check(a.velocity.is_zero_approx(),"finisher ends at the authored boundary")
 check_command_sources(a,session)
 print("NATIVE PARITY ",checks," checks, ",failures," failures")
 w.queue_free();await process_frame;quit(1 if failures else 0)

# Exercise the same managed movement entry from isolated previews and the
# full actor turn. Replacing (rather than clearing) the job list mirrors
# replication before a newly owned unit runs its first weapon tick.
func check_command_sources(a,session) -> void:
 a.configure(session.default_config("RGM_79"))
 a.set_deployment_pending(false)
 a.position=Vector2(4000,3000);a.collision_mask=0;a.collision_layer=0
 a.facing=0;a.order_aim=Vector2.RIGHT;a.order_move=Vector2.RIGHT
 a.motor.adaptability={"ground":100,"forest":65,"mountain":55,"water":37,"air":81,"space":92}
 a.terrain_kind="forest"
 check(is_equal_approx(a.motor.terrain_mobility(),0.65),"pre-move forest sample")
 a.terrain_kind="mountain"
 check(is_equal_approx(a.motor.terrain_mobility(),0.55),"pre-move mountain sample")
 a.abilities.flying=true
 check(is_equal_approx(a.motor.terrain_mobility(),0.81),"air above terrain")
 a.submerged=true
 check(is_equal_approx(a.motor.terrain_mobility(),0.37),"submerged before takeoff")
 a.in_space=true
 check(is_equal_approx(a.motor.terrain_mobility(),0.92),"space overrides residual flight or water flags")
 a.in_space=false;a.submerged=false;a.abilities.flying=false;a.terrain_kind="ground"
 a.arsenal.stream_heading=PI/2
 a.motor.step(1.0/60)
 check(is_equal_approx(a.facing,a.motor.turns[0]/60.0),"beam direction overrides aim")
 a.arsenal.stream_heading=INF
 a.order_guard=true
 a.arsenal.jobs=[{"payload":{"locksActions":true}}]
 a.arsenal.channel_target=a.position+Vector2.UP*200
 a.order_aim=Vector2.UP;a.velocity=Vector2.ZERO
 a.motor.step(1.0/60)
 check(not a.guarding and a.velocity.is_zero_approx() and is_equal_approx(a.facing,-PI/2),"queued action locks steering")
 a.arsenal.jobs=[{"payload":{"locksActions":false}}]
 a.motor.step(1.0/60)
 check(not a.guarding and a.velocity.x>0,"mobile firing job blocks guard alone")
 a.arsenal.jobs=[]
 a.motor.step(1.0/60)
 check(a.guarding and a.visual.guarding,"guard resumes after queue replacement")
 a.order_guard=false;a.arsenal.counter_stance=true
 a.motor.step(1.0/60)
 check(not a.guarding and a.visual.guarding,"counter guard remains presentation only")
 a.arsenal.counter_stance=false
 a.order_boost=true;a.order_aim=Vector2.RIGHT;a.facing=0
 var before:int=a.motor.native_kernel.steps()
 a.tick(1.0/60)
 check(a.motor.native_kernel.steps()==before+1 and a.boosting and a.visual.boosting and a.visual.moving and not a.visual.guarding,"actor tick flushes motion pose exactly once")
