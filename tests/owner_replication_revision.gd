extends SceneTree
var failures:=0
var checks:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var c=root.get_node("LobbyClient");var session=root.get_node("Session");var cfg=session.default_config("RGM_79")
 var formation=[cfg,cfg,cfg,cfg]
 c.battle={"id":67,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Owner","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
 c.peer_id=1;load("res://scripts/network/online_battle.gd").configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false)
 c.peer_id=2;load("res://scripts/network/online_battle.gd").configure_session()
 var guest=load("res://scripts/battle_world.gd").new();root.add_child(guest);guest.set_physics_process(false);guest.set_process(false);guest.network.set_physics_process(false)
 var target=host.actors[1];target.entry_remaining=0;target.invulnerable=0;target.position=Vector2(4000,3000)
 host.network.phase="playing";host.suspended=false
 for actor in host.actors:actor.set_deployment_pending(false);actor.entry_remaining=0
 var seq:=100
 var snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 var a=guest.player;a.set_deployment_pending(false);a.entry_remaining=0;a.invulnerable=0;a.collision_layer=0;a.collision_mask=0
 var start:Vector2=a.position
 guest.submit_command(a.actor_id,{"move":Vector2.DOWN,"aim":Vector2.RIGHT,"boost":true})
 guest._physics_process(1.0/60)
 check(a.position.distance_to(start)>0,"local movement does not wait for any network reply")
 check(guest.ai_updates==0,"owner simulation does not run AI")
 var here:Vector2=a.position;var heat:float=a.boost_heat
 seq+=1;snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(a.position==here and a.boost_heat==heat,"ordinary authority snapshot cannot pull owner motion or fuel backwards")
 guest.network.target_age=0;guest.network.present(0.1)
 check(a.position==here,"presentation interpolation never moves local owner")
 var gun:int=a.model.main_slots[1];a.slot=gun;a.arsenal.switch_remaining=0
 var ammo:int=a.ammo[gun];a.order_fire=true;a.order_boost=false
 a.arsenal.trigger(gun)
 for i in range(30):a.arsenal.step(1.0/60)
 check(a.ammo[gun]<ammo or a.arsenal.reserves[gun]<a.arsenal.reserve_capacity(gun),"owner consumes weapon ammunition immediately")
 check(not guest.projectiles.is_empty(),"owner sees immediate cosmetic shot")
 check(not guest.network.owners.outbox.is_empty(),"owner queues sequenced combat events")
 var saved_ammo:Array=a.ammo.duplicate();var jobs:int=a.arsenal.jobs.size()
 seq+=1;snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(a.ammo==saved_ammo and a.arsenal.jobs.size()==jobs,"snapshot cannot reset local ammo or burst jobs")
 a.order_fire=false;a.order_boost=false;a.order_move=Vector2.DOWN
 var outage_start:Vector2=a.position
 for i in range(60):guest._physics_process(1.0/60);guest.network.present(1.0/60)
 check(a.position.distance_to(outage_start)>10 and guest.camera.position==a.position,"one second without snapshots never stalls local movement or camera")
 here=a.position
 var state=guest.network.owners.capture(a)
 c.peer_id=1
 var fire_state:Dictionary=state.duplicate(true)
 fire_state.events=[]
 for envelope in state.events:
  if envelope[1][0]=="hit":break
  fire_state.events.append(envelope)
 host.network.owners.accept(target,fire_state)
 check(not host.projectiles.is_empty(),"authority creates shot before processing client contact")
 host.network.owners.accept(target,state)
 check(target.position==here,"authority accepts owner position instead of resimulating input")
 check(target.ammo==a.ammo,"owner weapon data accepted")
 var shots:int=host.projectiles.size();host.network.owners.accept(target,state)
 check(host.projectiles.size()==shots,"duplicate event does not fire twice")
 var bad=state.duplicate(true);bad.position=Vector2(INF,0)
 host.network.owners.accept(target,bad)
 check(target.position.is_finite(),"nonfinite owner state rejected")
 bad=state.duplicate(true);bad.motion[0]="invalid"
 host.network.owners.accept(target,bad)
 check(target.velocity is Vector2,"malformed typed state rejected")
 target.stun_remaining=1;target.health.knocked_down=true;host.network.owners.consequences(target,"stagger")
 var before:Vector2=target.position;bad=state.duplicate(true);bad.position+=Vector2(500,0)
 host.network.owners.accept(target,bad)
 check(target.position==before,"pre-stagger state cannot overwrite combat consequence")
 c.peer_id=2;seq+=1;snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(a.stun_remaining>0 and a.health.knocked_down,"owner receives authoritative stagger")
 a.abilities.by_id.emergency_evasion={};target.abilities.by_id.emergency_evasion={} # Same fixture skill on owner and authority.
 a.boost_exhausted=false;a.boost_heat=0
 check(a.abilities.try_evade(),"owner can evade out of confirmed stagger immediately")
 a.abilities.step(0.08)
 var roll_time:float=a.abilities.evasion
 c.peer_id=1;host.network.owners.accept(target,guest.network.owners.capture(a));c.peer_id=2
 check(is_equal_approx(target.abilities.evasion,roll_time),"late evasion feedback does not restart the roll")
 check(target.stun_remaining==0 and target.abilities.evasion>0 and target.visual.state_clip.is_empty(),"evasion event clears shared stagger and synchronizes damage-reduction state")
 host.network.owners.consequences(target,"shieldBreak")
 target.abilities.evasion=0;target.boost_exhausted=false;target.boost_heat=0
 seq+=1;snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(is_equal_approx(a.abilities.evasion,roll_time) and a.boost_heat==100 and not a.boost_exhausted,"a stale correction preserves the active roll and remaining fuel")
 a.abilities.evasion=0;a.boost_exhausted=false;a.abilities.runtime_mechanics=true
 for i in 6:
  a.order_boost=bool(i%2);a.sim_time+=0.02;a.abilities.step(0.02)
 check(a.abilities.evasion==0 and not a.abilities.try_evade(),"rapid Shift edges cannot retrigger after rollback")
 target.hp=0;target.die(host.player);seq+=1;snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(a.hp<=0,"owner receives authoritative death")
 host.network.owners.spawned(target);target.restore();target.entry_remaining=0
 before=target.position;host.network.owners.accept(target,state)
 check(target.position==before,"previous deployment packets cannot move respawned unit")
 seq+=1;snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(a.hp>0 and guest.network.owners.epoch(a)==host.network.owners.epoch(target),"new deployment resets local simulation baseline")
 guest.network.target_age=0.2;var remote=guest.actors[0];remote.hp=remote.attributes.hp;remote.entry_remaining=0;remote.stun_remaining=0;remote.velocity=Vector2(100,0)
 guest.network.targets[0]={"from":Vector2(100,100),"to":Vector2(100,100)}
 guest.network.present(0.01)
 check(remote.position.x>100 and remote.position.x<=115,"remote actor uses bounded velocity prediction")
 c.state="reconnecting";guest.network._connection_changed()
 check(guest.suspended and not guest.network.owners.initialized,"disconnect invalidates stale owner baseline")
 c.state="connected";guest.network._connection_changed();seq+=1;snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(not guest.suspended and guest.network.owners.initialized,"fresh snapshot resumes local owner after reconnect")
 # Run a return with the authority actively receiving owner motion.
 c.peer_id=1
 host.network.owners.accept(target,guest.network.owners.capture(a))
 check(host.network.owners.remote(target),"authority uses guest simulation path")
 target.order_fire=false;target.order_move=Vector2.ZERO;target.order_boost=false;target.order_secondary=false
 target.arsenal.reset()
 host._apply_command(target,{"emergency_return":true})
 check(target.emergency_return_remaining>0,"remote emergency return starts its countdown")
 target.emergency_return_remaining=0.04
 host._physics_process(0.05)
 check(target.awaiting_deployment and target.emergency_return_ready,"remote countdown reaches destination selection")
 c.peer_id=2
 seq+=1;snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 var destination=str(host.deployment_choices(target.team)[0].id)
 var retained_ammo=target.ammo.duplicate()
 guest.network.command({"return_destination":destination})
 guest._physics_process(0.016)
 check(a.awaiting_deployment and a.entry_remaining==0,"guest waits for authority instead of dropping twice")
 c.peer_id=1
 host.network.receive({"type":"battle_input","peer":2,"data":host.network.Codec.pack({"seq":999,"command":{"return_destination":destination}})})
 host._physics_process(0.016)
 c.peer_id=2
 seq+=1;snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 guest.network.present(0.016)
 check(not a.awaiting_deployment and a.entry_remaining>a.Entry.SETTLE and a.position==target.position and a.ammo==retained_ammo,"guest gets airdrop at confirmed position and retains ammo")
 check(a.presentation_active and a.visual.boosting and a.visual.position.length()>100,"guest draws the incoming unit above the selected base")
 var drop:float=a.entry_remaining
 guest._physics_process(0.04)
 check(drop>0 and a.entry_remaining<drop and a.entry_remaining>0,"airdrop advances on guest")
 # A live returning owner must not take the respawn path at the end of a trip.
 c.peer_id=1
 a.emergency_return_finished_msec-=10000 # Advance the wall-clock guard past the next 10 s preparation.
 var point=host.control_points[0];point.owner=target.team
 target.entry_remaining=0;target.hp-=100;target.ammo[0]=1
 target.set_deployment_pending(true);target.emergency_return_ready=true;target.emergency_return_remaining=0.0
 var retained_hp=target.hp
 retained_ammo=target.ammo.duplicate()
 var landing=host.deployment_position(target.team,target.spawn_index,point)
 host.network.receive({"type":"battle_input","peer":2,"data":host.network.Codec.pack({"seq":1000,"command":{"return_destination":str(point.id)}})})
 host._physics_process(0.016)
 c.peer_id=2
 seq+=1;snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(a.awaiting_deployment and guest.reinforcements.has(a.actor_id),"guest remains pending during return transport")
 c.peer_id=1
 point.owner=1-target.team
 host.elapsed+=5;host._step_reinforcements()
 c.peer_id=2
 seq+=1;snapshot=host.network.make_snapshot();snapshot.seq=seq;guest.network.apply_snapshot(snapshot)
 check(not a.awaiting_deployment and a.entry_remaining>0 and a.position==landing,"guest receives return drop after point capture")
 check(a.ammo==retained_ammo and a.hp==retained_hp and not guest.reinforcements.has(a.actor_id),"returning owner keeps ammo and HP")
 var forms:=0
 for entry in root.get_node("Catalog").entries:
  var config:Dictionary=session.default_config(entry.id)
  var model:Dictionary=session.model(config)
  if not model.unit.get("abilities",[]).any(func(skill):return skill.type=="transform"):continue
  a.configure(config);target.configure(config);a.entry_remaining=0;target.entry_remaining=0
  a.abilities.transformed=true;a.change_form(true)
  var transformed=guest.network.owners.capture(a)
  c.peer_id=1;host.network.owners.accept(target,transformed);c.peer_id=2
  check(target.config.get("transformed",false) and target.ammo.size()==a.ammo.size(),"owner transformation accepted: "+str(entry.id));forms+=1
 check(forms>0,"transformation cases exercised")
 host.queue_free();guest.queue_free();c.battle={};c.state="disconnected";await process_frame
 print("OWNER REPLICATION ",checks," checks, ",failures," failures");quit(failures)
