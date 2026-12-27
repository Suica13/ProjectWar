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
 var bazooka=session.default_config("RGM_79","bazooka")
 var rifle=session.default_config("RX_79_G","beam_rifle")
 var roster=[{"id":1,"team":0,"name":"Host","formation":[config,config,config,config]},{"id":2,"team":1,"name":"Guest","formation":[bazooka,rifle,config,config]},{"id":-1,"team":1,"name":"Ally","bot":true},{"id":-2,"team":0,"name":"Enemy","bot":true}]
 session.editor_full_mastery=false
 session.unit_experience.clear()
 var cap=int(root.get_node("Catalog").model(rifle).cost)-1
 check(not session.formation_issues({"team":1,"formation":[rifle]},{"unit_cost_limit":cap}).is_empty(),"lobby checks the submitted kit cost independently of server mastery")
 c.battle={"id":42,"authority":1,"members":roster,"room":{"map":"DENSE_FOREST","duration":180,"fog_of_war":true},"capacity":4,"seed":123}
 # The dedicated worker has no player mastery. The guest has both kits.
 c.peer_id=1
 var net_script=load("res://scripts/network/online_battle.gd");net_script.configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false);host.ai_enabled=false
 host.network.phase="playing";host.suspended=false
 for actor in host.actors:actor.set_deployment_pending(false);actor.entry_remaining=0
 host.network.spawn(host.network.actor_for(2),{"slot":0,"base":0})
 host.network.actor_for(2).entry_remaining=0
 check(host.network.actor_for(2).weapon_data().id=="EF_HypeBazooka","authority equips guest's second main despite its own level-one profile")
 session.editor_full_mastery=true
 c.peer_id=2;net_script.configure_session()
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen);screen.set_process(false);screen.set_physics_process(false)
 var guest=screen.world;guest.set_physics_process(false);guest.network.set_physics_process(false)
 guest.network.apply_snapshot(host.network.make_snapshot())
 screen.deploying=false;screen.first_deployment=false;screen.deployment.hide()
 check(guest.player.weapon_data().id=="EF_HypeBazooka" and guest.player.slot==guest.player.model.main_slots[1] and guest.player.visual.weapon_slot==guest.player.slot,"guest starts with kit weapon two")
 var target=host.network.actor_for(2);target.invulnerable=0;target.shield_hp=0
 var stale=host.network.make_snapshot().duplicate(true)
 target.apply_weapon_hit({"trueDamage":target.attributes.hp+1},target.position,null)
 guest.network.apply_events(host.network.events.duplicate(true))
 check(screen.deploying and guest.player.hp<=0,"reliable death starts guest UI before snapshot")
 guest.network.apply_snapshot(stale);screen._process(0.01)
 check(screen.deploying and guest.player.hp<=0,"older live snapshot cannot close death UI")
 check(not guest.player.model.presentation.get("deathTransition",{}).is_empty(),"guest has glitch transition assets")
 screen._process(2.98)
 guest.fog_of_war.refresh(guest)
 check(not screen.spectating and guest.fog_of_war.death_view and guest.fog_of_war.observer==guest.player,"guest keeps view during death replay")
 screen._process(0.02)
 check(not guest.fog_of_war.death_view and guest.fog_of_war.observer==guest.camera_target,"guest hands off fog at three seconds")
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
 session.editor_full_mastery=false
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0})})
 check(target.weapon_data().id=="EF_GroundTypeBeamRifle","authority uses selected rifle kit on redeployment")
 session.editor_full_mastery=true
 screen.requested_slot=0
 guest.network.pending.slot=0
 guest.commands[guest.player.actor_id]={"slot":0}
 guest.network.apply_snapshot(host.network.make_snapshot());screen._process(0.01)
 check(screen.requested_slot==-1 and not guest.network.pending.has("slot") and not guest.commands.get(guest.player.actor_id,{}).has("slot"),"old switch commands cannot override the spawn weapon")
 check(guest.player.weapon_data().id=="EF_GroundTypeBeamRifle" and guest.player.slot==guest.player.model.main_slots[1] and guest.player.visual.weapon_slot==guest.player.slot,"guest redeploys with kit weapon two")
 check(guest.player.hp>0 and not screen.deploying and guest.player.entry_remaining>0,"guest can deploy next unit and leave death UI")
 check(guest.camera.position==guest.player.position,"redeployment camera follows own unit immediately")
 # A bot can deploy the exact same loadout again. Its previous death may
 # still be in the reliable queue when the new snapshot arrives.
 c.peer_id=1
 var bot=host.actors[1]
 var replica=guest.actors[bot.actor_id]
 var formation=host.ai_formations[bot.actor_id]
 formation.slots[1]=config.duplicate(true);formation.active=0
 bot.configure(config);bot.set_deployment_pending(false)
 bot.invulnerable=0;bot.shield_hp=0;bot.entry_remaining=0
 bot.position=target.position+Vector2(110,0)
 host.network.events.clear()
 bot.apply_weapon_hit({"trueDamage":bot.attributes.hp+1},bot.position,null)
 var deaths=host.network.events.filter(func(event):return event[0]=="death")
 c.peer_id=2
 guest.network.apply_snapshot(host.network.make_snapshot())
 check(replica.hp<=0 and replica.visual.dead and deaths.size()==1,"guest sees AI death")
 c.peer_id=1
 bot.respawn_remaining=0
 host._physics_process(0.016)
 check(bot.hp==bot.attributes.hp and bot.hp>0,"authority redeploys AI at full HP")
 bot.position=target.position+Vector2(110,0);bot.entry_remaining=0
 c.peer_id=2
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 guest.network.apply_events(deaths)
 guest.camera.position=guest.player.position
 guest.network.present(0.06)
 check(replica.hp==bot.hp and not replica.visual.dead,"stale death cannot mark a redeployed AI as a wreck")
 check(replica.presentation_active and not replica.plate_visible() and not replica.role_badge.visible and not replica.silhouette,"unlocked enemy respawns without nameplate")
 screen.touch_mode=true;screen.stick_aim_offset=replica.position-guest.player.position;screen.lock_target=null
 screen._toggle_lock()
 check(screen.lock_target==replica and replica.plate_visible() and replica.role_badge.visible,"guest lock reveals the redeployed enemy")
 screen._toggle_lock()
 check(not replica.plate_visible() and not replica.role_badge.visible,"guest unlock hides badge, name and HP")
 # Progress is evaluated on the pilot's machine, even when the host has no tasks.
 c.peer_id=1
 host.network.events.clear()
 session.task_states.clear();session.task_progress.clear()
 host.record_damage(bot,target,100,"beam_rifle")
 host._task_event(target,"kills",bot,"beam_rifle")
 host._task_event(target,"capture")
 var batch=host.network.events.filter(func(e):return e[0]=="task" and load("res://scripts/network/battle_events.gd").critical(e))
 check(batch.size()==3 and session.task_progress.is_empty(),"authority relays remote hits, kills and captures without local credit")
 session.task_states={"EFSF_Main_01":"accepted","ZEON_Main_01":"accepted","EFSF_Main_02":"accepted"}
 guest.network.apply_events(batch)
 check(session.task_progress.is_empty(),"a different peer ignores task events")
 c.peer_id=2
 guest.network.apply_events(codec.unpack(codec.pack({"events":batch})).events)
 check(session.task_objective_progress("EFSF_Main_01",0)==1 and session.task_objective_progress("ZEON_Main_01",0)==0,"guest receives credit only for its own unit faction and era")
 guest._task_result({"winner":guest.player.team})
 check(session.task_objective_progress("EFSF_Main_02",0)==1,"guest receives match completion")
 screen.queue_free();host.queue_free();await process_frame;await process_frame
 print("ONLINE DEATH UI ",checks," checks, ",failures," failures");quit(failures)
