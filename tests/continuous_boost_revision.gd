extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 create_timer(120).timeout.connect(func():quit(2))
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=1;s.room.enemies=1
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 var a=w.player
 var entries:Array=root.get_node("Catalog").entries.filter(func(e):return not e.get("wip",false))
 for native in [false,true]:
  for entry in entries:
   a.configure(s.default_config(entry.id));a.awaiting_deployment=false;a.entry_remaining=0;a.invulnerable=1000;a.collision_mask=0;a.collision_layer=0;a.position=Vector2(4000,3000)
   a.motor.use_native=native;a.order_move=Vector2.RIGHT;a.order_aim=Vector2.RIGHT;a.order_boost=true;a.order_fire=false;a.order_secondary=false;a.order_flight=false;a.order_system=false;a.order_boost_system=false;a.order_transform=false
   if not a.motor.boost_allowed or a.motor.boost_capacity<=a.motor.boost_start_use+26 or a.motor.boost_use<=0:continue
   var crossed_twenty_five:=false;var jumped:=false;var previous_remaining:float=a.motor.boost_capacity;var exhausted:=false
   var max_ticks:=ceili(a.motor.boost_capacity/a.motor.boost_use*60)+180
   for frame in range(max_ticks):
    a.tick(1.0/60)
    var remaining:float=a.motor.boost_capacity-a.boost_heat
    if remaining<=25 and remaining>0:crossed_twenty_five=true
    if frame>0 and previous_remaining-remaining>maxf(1,a.motor.boost_use/60*2):jumped=true
    if a.boost_exhausted:
     exhausted=true
     check(previous_remaining<1.0 and remaining<=0.001,"capacity exhausted continuously: "+entry.id+" native="+str(native))
     break
    previous_remaining=remaining
   check(crossed_twenty_five and not jumped and exhausted,"no premature 25-point drain: "+entry.id+" native="+str(native))
 w.queue_free();await process_frame;await process_frame
 print("CONTINUOUS BOOST ",checks," checks, ",failures," failures");quit(failures)
