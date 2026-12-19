extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 root.size=Vector2i(1600,900)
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
 screen.set_process(false);screen.set_physics_process(false)
 screen.deploying=false;a.awaiting_deployment=false;a.show()
 a.visual.position=Vector2(0,-20);a.visual.rotation=1.2
 check(screen.player_marker is Line2D and screen.player_marker.closed and screen.player_marker.texture==null,"status ring is drawn without a static texture")
 world.camera.position=a.position
 world.camera.make_current()
 for zoom in [0.4,0.75,1.5]:
  screen.displayed_zoom=zoom
  world.camera.zoom=Vector2.ONE*zoom*screen.altitude_zoom/screen.view_shrink
  # The battle camera commits its canvas transform on physics ticks.
  await physics_frame
  await physics_frame
  world.camera.force_update_scroll()
  screen._update_player_marker()
  var marker=screen.player_marker
  var center:Vector2=a.visual.get_global_transform_with_canvas().origin*screen.view_shrink
  var offset:Vector2=(marker.position-center)*root.get_final_transform().get_scale()
  check(marker.visible and absf(offset.x)<=0.501 and absf(offset.y)<=0.501 and marker.global_rotation==0,"local marker follows elevation without rotating")
  var pixel_transform:Transform2D=root.get_final_transform()*marker.get_global_transform_with_canvas()
  check(pixel_transform.get_scale().is_equal_approx(Vector2.ONE*(0.5*zoom/0.4)),"marker scales from half size at the widest view, zoom "+str(zoom))
  var rest:Vector2=marker.position
  world.camera.offset=Vector2(5,-4)
  world.camera.force_update_scroll()
  screen._update_player_marker()
  check(marker.position.distance_to(rest)<0.01,"impact shake does not displace the marker")
  screen.scope_pan=Vector2(18,0)
  world.camera.offset+=screen.scope_pan
  world.camera.force_update_scroll()
  screen._update_player_marker()
  check(marker.position.distance_to(rest-Vector2(18*zoom*screen.altitude_zoom,0))<0.01,"scope pan still moves the marker")
  screen.scope_pan=Vector2.ZERO
  world.camera.offset=Vector2.ZERO
  world.camera.force_update_scroll()
 root.size=Vector2i(1280,720)
 await process_frame
 screen._layout()
 a.visual.position=Vector2.ZERO
 screen._update_player_marker()
 check(screen.player_marker.position.y+172*screen.player_marker.scale.y<screen.weapon_bar.get_global_rect().position.y,"closest view clears the weapon cards at 720p")
 screen.spectating=true;screen.deploying=true;world.camera_target=world.actors[1];screen._layout()
 screen._update_player_marker()
 check(not screen.player_marker.visible,"spectating hides the local marker")
 check(screen._hud_actor()==world.camera_target and screen.hud.get_node("Radar").visible,"spectator keeps map and observes teammate HUD data")
 screen.queue_free();await process_frame;await process_frame
 print("SCOPE SPECTATOR failures=",failures);quit(failures)
