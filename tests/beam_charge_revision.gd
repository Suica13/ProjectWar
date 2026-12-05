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
 var a=world.player;a.configure(session.default_config("RX_77_2"))
 var slot:int=-1
 for i in range(a.model.weapons.size()):
  if a.model.weapons[i].get("type","")=="beam" and a.model.weapons[i].get("chargeSeconds",0)>0:slot=i;break
 check(slot>=0,"real charge beam exists")
 a.slot=slot;a.secondary_slot=-1;a.guarding=false;a.stun_remaining=0
 var w:Dictionary=a.weapon_data(slot)
 for charged in [false,true]:
  a.arsenal.reset();a.order_fire=true
  var duration:float=float(w.chargeSeconds)+0.1 if charged else 0.1
  for i in range(ceili(duration*60)):a.arsenal.step(1.0/60)
  check(a.arsenal.jobs.is_empty(),"holding charge does not discharge early")
  a.order_fire=false;a.arsenal.step(1.0/60)
  check(not a.arsenal.jobs.is_empty(),"release fires stage "+str(2 if charged else 1))
  if not a.arsenal.jobs.is_empty():
   var shot:Dictionary=a.arsenal.jobs[0].payload
   check(is_equal_approx(float(shot.damage),float(w.fullCharge.damage if charged else w.damage)),"stage damage uses source data")
   check(is_equal_approx(float(shot.heat.perShot),float(w.heat.fullCharge if charged else w.heat.perShot)),"stage heat uses source data")
 a.arsenal.reset();a.order_scoped=true;a.visual.weapon_slot=slot;a.visual.attack_clip="";a.visual.state_clip="";a.visual.update_pose(0.1,false)
 var pose:Dictionary=a.visual.pose_for(str(w.clip),0,false)
 var matched:=not pose.is_empty()
 for bone in ["RightArm","LeftArm","RightWeapon","LeftWeapon"]:
  for key in ["x","y","dir","height"]:
   if not is_equal_approx(float(a.visual.current_pose.get(bone,{}).get(key,0)),float(pose.get(bone,{}).get(key,0))):matched=false
 check(matched,"scope uses real firing hold pose without Stand suffix")
 check(a.visual.visibility_state().heldAttacking,"scope also selects firing equipment display state")
 screen.deploying=false;screen.deployment.hide();screen.intro_remaining=0;world.suspended=false
 a.arsenal.heats[slot]=75;screen.hud.queue_redraw();await process_frame;await process_frame
 screen.queue_free();await process_frame;await process_frame
 print("BEAM CHARGE failures=",failures);quit(failures)
