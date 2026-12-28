extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var a=world.player;a.configure(session.default_config("RGM_79"))
 var w:Dictionary={}
 for weapon in a.model.weapons:
  if weapon.get("parameters",{}).get("kind","")=="grenade":w=weapon.duplicate(true);break
 check(not w.is_empty(),"real grenade available")
 check(is_equal_approx(w.tuning.interval,2.5) and is_equal_approx(w.tuning.speed,900) and is_equal_approx(w.tuning.lifetime,1.953125),"interval +1.5s speed -25 percent lifetime +25 percent")
 var system=world.projectile_system
 var origin=Vector2(4000,3000);w.runtime_ground_target=origin+Vector2(300,0)
 a.position=origin
 system.fire(a,origin,Vector2.RIGHT,w)
 var p=system.active.back();var fuse:float=p.life
 check(p.life>p.flight,"fuse outlasts short throw flight")
 system.step(float(p.flight)+0.01)
 check(system.active.has(p) and p.position.is_equal_approx(p.destination) and p.life>0,"touchdown does not explode grenade")
 p.life=1.5;p.age=0.0625
 var first:Color=system.projectile_tint(p);p.age+=0.125
 check(first!=system.projectile_tint(p),"final two seconds flash")
 p.life=0.02;system.step(0.03)
 check(not system.active.has(p),"grenade explodes on fuse expiry")
 check(fuse>1.953,"runtime retains existing lifetime multiplier")
 world.queue_free();await process_frame;await process_frame
 print("GRENADE FUSE failures=",failures);quit(failures)
