extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var a=world.player
 for hz in [60,120]:
  a.configure(session.default_config("RGM_79"));a.position=Vector2(4000,3000);a.collision_mask=0;a.collision_layer=0;a.facing=0;a.velocity=Vector2.ZERO
  a.order_move=Vector2.RIGHT;a.order_aim=Vector2.RIGHT;a.order_boost=true;a.boosting=false;a.boost_exhausted=false;a.boost_heat=0;a.motor.boost_held=false;a.motor.boost_cooldown=0;a.stun_remaining=0
  for i in range(hz/5):a.motor.step(1.0/hz)
  var peak:float=a.velocity.length()
  for i in range(hz/2):a.motor.step(1.0/hz)
  var cruise:float=a.velocity.length()
  check(peak>cruise*1.1,"startup peak exceeds cruise, hz="+str(hz))
  check(absf(a.motor.startup_speed(100,0.2)-(100+a.motor.startup_bonus))<0.01,"startup uses unit data hold phase")
  a.model=a.model.duplicate(true)
  # Author overrides before compiling the strike table.
  var w:Dictionary=a.model.weapons[0];w.boostLungeSpeedPercent=80;w.boostLungeHeat=17
  w.combos[0].boostLungeSpeedPercent=80
  if w.combos.size()==1:w.combos.append(w.combos[0].duplicate(true))
  a.arsenal.reset()
  a.boost_heat=0;a.arsenal._begin_melee(0,0)
  check(a.boost_heat==17 and is_equal_approx(a.arsenal.boost_lunge_multiplier(),1.8),"first melee uses weapon speed and fuel data")
  var lunge:Vector2=a.arsenal.lunge_velocity();a.motor.step(1.0/hz)
  check(a.velocity.x>(cruise+lunge.x)*1.7,"boost melee surge reaches actual velocity without inertia dilution")
  a.arsenal._begin_melee(0,1)
  check(a.arsenal.boost_lunge_multiplier()==1,"second melee stage does not repeat boost surge")
  a.arsenal.combo=-1;a.order_boost=false;a.motor.boost_held=false
  for forced in [0,1,2,3]:
   a.model.unit.abilities=[{"id":"forced_injection","level":forced}] if forced else []
   a.motor.configure(a.model)
   for base in [240.0,480.0]:
    var expected:float=base+120.0*(1+forced)
    a.velocity=Vector2.ZERO;a.boosting=true;a.motor.boost_impulse_pending=true
    a.motor.apply_start_impulse(Vector2.RIGHT,base)
    check(is_equal_approx(a.velocity.x,expected) and is_equal_approx(a.motor.startup_speed(base,0.2),expected),"fixed boost bonus at %s forced=%s"%[base,forced])
 world.queue_free();await process_frame;await process_frame
 print("BOOST ACCELERATION failures=",failures);quit(failures)
