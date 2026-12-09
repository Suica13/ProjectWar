extends SceneTree
var failures := 0
func _initialize():call_deferred("run")
func check(ok: bool, label: String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 root.size=Vector2i(1280,720)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 var a=w.player
 var shadow=w.get_children().filter(func(n):return n.get_script()==load("res://scripts/components/unit_shadows.gd"))[0]
 shadow.set_process(false);session.settings.shadows=true;shadow._process(1.0/60)
 check(shadow.mask.size==Vector2i(640,360),"shadow target uses one quarter of screen pixels")
 var count:int=shadow.redraw_count
 shadow.elapsed=0
 for i in range(60):shadow._process(1.0/60)
 check(shadow.redraw_count-count==30,"shadow layer submission limited to 30 Hz")
 var point:=Vector2(4200,2600)
 check((shadow.output.global_transform*(shadow.shadow_transform*point)).distance_to(point)<0.01,"shadow projection round trips world coordinates")
 session.settings.shadows=false;count=shadow.redraw_count;shadow._process(1)
 check(not shadow.visible and shadow.redraw_count==count,"disabled shadows do not rebuild the mask")
 for native in [false,true]:
  var first_speeds={}
  for id in ["RGM_79","MS_09"]:
   a.configure(session.default_config(id));a.motor.use_native=native;a.position=Vector2(4000,3000);a.collision_mask=0;a.collision_layer=0;a.facing=0;a.velocity=Vector2.ZERO
   a.order_move=Vector2.RIGHT;a.order_aim=Vector2.RIGHT;a.order_boost=true;a.boosting=false;a.boost_exhausted=false;a.boost_heat=0;a.motor.boost_held=false;a.motor.boost_cooldown=0;a.stun_remaining=0;a.in_space=false;a.submerged=false;a.terrain_kind="ground"
   a.motor.step(1.0/60)
   first_speeds[id]=a.velocity.length()
   if id=="MS_09":
    check(a.velocity.length()>0 and a.velocity.length()<a.motor.speeds[6]*0.1,"Dom starts below 10 percent cruise, native="+str(native))
    var first:float=a.velocity.length()
    for i in range(29):a.motor.step(1.0/60)
    check(a.velocity.length()>first and a.velocity.length()<a.motor.speeds[6],"Dom gradually accelerates without launch overshoot")
    print("DOM native=",native," first_frame=",first," half_second=",a.velocity.length()," base_cruise=",a.motor.speeds[6])
  check(first_speeds.MS_09<first_speeds.RGM_79,"hover startup remains slower than ordinary MS")
 # A raw MOD difference of 0.1 is ten panel points: preserve the full 24 world units/s.
 var units=load("res://scripts/core/mobility_units.gd")
 check(is_equal_approx(units.speed({"mobility":{"units":"mod_panel","moveSpeed":75}},"move")-units.speed({"mobility":{"units":"mod_panel","moveSpeed":65}},"move"),24.0),"MOD 0.1 speed difference survives conversion exactly")
 w.queue_free();await process_frame;await process_frame
 print("SHADOW HOVER failures=",failures);quit(failures)
