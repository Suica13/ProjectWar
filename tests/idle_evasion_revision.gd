extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var a=world.player;a.configure(session.default_config("RGM_79"));a.visual.state_clip="";a.visual.dead=false;a.visual.moving=true;a.visual.boosting=false;a.order_scoped=false;a.elevation=1;a.in_space=false
 a.visual.update_pose(0.1,false)
 var rest:Dictionary=a.visual.pose_for("Common_Idle",0.0)
 a.visual.moving=false;a.visual.update_pose(0.5,false)
 check(a.visual.current_pose==rest,"neutral pose holds during one second idle delay")
 a.visual.update_pose(0.6,false)
 var animated:Dictionary=a.visual.pose_for("Common_Idle",a.visual.clock)
 check(a.visual.current_pose!=rest and a.visual.current_pose!=animated,"idle blends in after one second")
 a.visual.update_pose(0.2,false)
 check(a.visual.current_pose==a.visual.pose_for("Common_Idle",a.visual.clock),"full idle resumes after the blend")
 a.visual.moving=true;a.visual.update_pose(0.1,false);a.visual.moving=false;a.visual.update_pose(0.1,false)
 a.visual.play_attack("Common_Shoot_A");a.visual.update_pose(0.1,false)
 check(a.visual.current_pose==a.visual.pose_for("Common_Shoot_A",0.1,false),"new attack immediately overrides held pose")
 a.abilities.evasion=a.abilities.EVASION_DURATION*0.75;var early:float=a.abilities.evasion_rotation()
 a.abilities.evasion=a.abilities.EVASION_DURATION*0.25;var late:float=a.abilities.evasion_rotation()
 check(early>TAU*0.25 and TAU-late<early,"evasion rotates fast first and brakes toward completion")
 a.abilities.evasion=0;a.visual.attack_clip="";a.presentation_active=true;a.silhouette=false;a.boost_exhausted=true;a.visual.boosting=false;a.visual.moving=false
 a.abilities.evasion=0.5;world.propulsion_fx.step(0.01);world.propulsion_fx._process(0)
 check(world.propulsion_fx.jet_batch.visible_instance_count>0,"evasion keeps jet effects despite exhausted fuel")
 world.queue_free();await process_frame;await process_frame
 print("IDLE EVASION failures=",failures);quit(failures)
