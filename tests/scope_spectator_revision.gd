extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 var world=screen.world;world.set_physics_process(false);world.ai_enabled=false
 var a=world.player;a.configure(session.default_config("EMS_10_1"))
 for i in range(a.model.weapons.size()):
  if a.model.weapons[i].get("category","")=="sniper":a.slot=i;break
 a.visual.weapon_slot=a.slot;a.order_scoped=true;a.visual.state_clip="";a.visual.attack_clip="";a.visual.update_pose(0.1,false)
 var clip:String=str(a.weapon_data().clip)+"_Stand"
 var expected:Dictionary=a.visual.pose_for(clip,0,false)
 var matched:=not expected.is_empty()
 for key in ["x","y","dir","height"]:
  if not is_equal_approx(float(a.visual.current_pose.get("RightArm",{}).get(key,0)),float(expected.get("RightArm",{}).get(key,0))):matched=false
 check(matched,"scope applies weapon holding pose")
 a.configure(session.default_config("RGM_79"));a.collision_layer=0;a.collision_mask=0;a.position=Vector2(4000,3000);a.facing=0;a.order_move=Vector2.RIGHT;a.order_aim=Vector2.RIGHT;a.order_boost=false;a.stun_remaining=0
 for native in [false,true]:
  a.motor.use_native=native;a.order_scoped=false
  for i in range(180):a.motor.step(1.0/60)
  var normal:float=a.velocity.length();a.order_scoped=true
  for i in range(180):a.motor.step(1.0/60)
  check(absf(a.velocity.length()/normal-0.75)<0.001,"scope movement is 75 percent, native="+str(native))
 check(is_equal_approx(a.motor.startup_bonus,120.0),"normal startup adds 50 panel points")
 var p={"ground":true,"age":0.3,"flight":0.2,"life":2.0,"position":Vector2(100,100),"direction":Vector2.RIGHT,"elevation":1.0,"speed":900,"weapon":{"parameters":{"kind":"grenade"},"projectile":{}}}
 var high:float=world.projectile_system.visual_position(p).y;p.speed=450
 check(world.projectile_system.visual_position(p).y>high,"grenade bounce height scales with speed")
 screen.spectating=true;screen.deploying=true;world.camera_target=world.actors[1];screen._layout()
 check(screen._hud_actor()==world.camera_target and screen.hud.get_node("Radar").visible,"spectator keeps map and observes teammate HUD data")
 screen.queue_free();await process_frame;await process_frame
 print("SCOPE SPECTATOR failures=",failures);quit(failures)
