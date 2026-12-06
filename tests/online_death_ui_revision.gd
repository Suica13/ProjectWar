extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(30).timeout.connect(func():quit(1))
 var c=root.get_node("LobbyClient");var session=root.get_node("Session")
 var config=session.default_config("RGM_79")
 var roster=[{"id":1,"team":0,"name":"Host","formation":[config,config,config,config]},{"id":2,"team":1,"name":"Guest","formation":[config,config,config,config]},{"id":-1,"team":1,"name":"Ally","bot":true}]
 c.battle={"id":42,"authority":1,"members":roster,"room":{"map":"DENSE_FOREST","duration":180},"capacity":3,"seed":123}
 c.peer_id=1
 var net_script=load("res://scripts/network/online_battle.gd");net_script.configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false);host.ai_enabled=false
 host.network.phase="playing";host.suspended=false
 for actor in host.actors:actor.set_deployment_pending(false);actor.entry_remaining=0
 c.peer_id=2;net_script.configure_session()
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen);screen.set_process(false);screen.set_physics_process(false)
 var guest=screen.world;guest.set_physics_process(false);guest.network.set_physics_process(false)
 guest.network.apply_snapshot(host.network.make_snapshot())
 screen.deploying=false;screen.first_deployment=false;screen.deployment.hide()
 var target=host.network.actor_for(2);target.invulnerable=0;target.shield_hp=0
 var stale=host.network.make_snapshot().duplicate(true)
 target.apply_weapon_hit({"trueDamage":target.attributes.hp+1},target.position,null)
 guest.network.apply_events(host.network.events.duplicate(true))
 check(screen.deploying and guest.player.hp<=0,"reliable death starts guest UI before snapshot")
 guest.network.apply_snapshot(stale);screen._process(0.01)
 check(screen.deploying and guest.player.hp<=0,"older live snapshot cannot close death UI")
 check(not guest.player.model.presentation.get("deathTransition",{}).is_empty(),"guest has glitch transition assets")
 screen._process(screen.death_black_time())
 check(screen.spectating and is_instance_valid(guest.camera_target),"spectator target selected while screen is black")
 screen.death_elapsed=screen.death_transition_duration()+10.5
 check(is_equal_approx(screen.redeploy_black_alpha(),0.5),"redeployment fades into black over one second")
 screen._process(0.5)
 check(screen.deployment.visible and is_equal_approx(screen.redeploy_black_alpha(),1),"deployment opens at full black")
 screen._process(1.0)
 check(is_zero_approx(screen.redeploy_black_alpha()),"redeployment fades out over one second")
 c.peer_id=1;host.network.owners.remote_age[target.actor_id]=0.0
 for i in range(24):host._physics_process(1.0)
 check(target.death_age>=24 and target.respawn_remaining<=0,"remote death timer expires on authority")
 c.peer_id=2
 var codec=load("res://scripts/network/battle_codec.gd")
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0})})
 guest.network.apply_snapshot(host.network.make_snapshot());screen._process(0.01)
 check(guest.player.hp>0 and not screen.deploying and guest.player.entry_remaining>0,"guest can deploy next unit and leave death UI")
 check(guest.camera.position==guest.player.position,"redeployment camera follows own unit immediately")
 screen.queue_free();host.queue_free();await process_frame;await process_frame
 print("ONLINE DEATH UI ",checks," checks, ",failures," failures");quit(failures)
