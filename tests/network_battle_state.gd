extends SceneTree
var checks:=0
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(20).timeout.connect(func():quit(1))
 var client=root.get_node("LobbyClient");var session=root.get_node("Session")
 var config=session.default_config("RGM_79")
 var roster=[{"id":1,"team":0,"name":"Host","formation":[config,config,config,config]},{"id":-1,"team":0,"name":"AI A","bot":true},{"id":2,"team":1,"name":"Guest","formation":[config,config,config,config]},{"id":-2,"team":1,"name":"AI B","bot":true}]
 client.battle={"id":42,"authority":1,"members":roster,"room":{"map":"DENSE_FOREST","duration":180},"capacity":4,"seed":123}
 client.peer_id=1
 load("res://scripts/network/online_battle.gd").configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false)
 client.peer_id=2
 load("res://scripts/network/online_battle.gd").configure_session()
 var guest=load("res://scripts/battle_world.gd").new();root.add_child(guest);guest.network.set_physics_process(false)
 host.network.phase="playing";host.suspended=false
 check(host.is_authority and not guest.is_authority,"only designated simulation is authoritative")
 var target=host.actors[2];target.invulnerable=0;target.shield_hp=0
 target.take_damage(1000,host.player.position,host.player)
 target.supplying=true;target.boost_heat=38;target.dp=200;target.velocity=Vector2(45,23)
 target.arsenal.reserves[0]=7
 target.arsenal.lock_targets[0]=host.player
 target.arsenal.weapon_ready[0]=0.25
 target.arsenal.jobs=[{"payload":{"locksActions":true}}]
 var legal_slot=target.slot
 host._apply_command(target,{"slot":999})
 check(target.slot==legal_slot,"network cannot select unequipped main weapon")
 var clash_record={"a":host.actors[0],"b":target,"elapsed":0.7,"progress":0.2,"spark":0.0}
 target.clash={"record":clash_record,"side":-1,"slot":0,"accepted":1,"used":0,"held":false,"position":target.position,"facing":target.facing}
 var shooter=host.actors[1]
 var shot_weapon=shooter.model.weapons.filter(func(w):return w.has("projectile"))[0].duplicate(true)
 shot_weapon.projectile.scale=3.7
 host.projectile_system.fire(shooter,shooter.position,Vector2.RIGHT,shot_weapon)
 shooter.configure(session.default_config("MS_06F"))
 var schema=load("res://scripts/network/snapshot_schema.gd")
 for actor in host.actors:
  check(schema.actor_values(actor)==host.network.values(actor,host.network.ACTOR_FIELDS),"actor column layout matches schema")
  check(schema.arsenal_values(actor.arsenal)==host.network.values(actor.arsenal,host.network.ARSENAL_FIELDS),"weapon column layout matches schema")
  check(schema.visual_values(actor.visual)==host.network.values(actor.visual,host.network.VISUAL_FIELDS) and schema.ability_values(actor.abilities)==host.network.values(actor.abilities,host.network.ABILITY_FIELDS),"animation and skill columns match schema")
 var record=host.stats_for(host.player)
 record.points=1250.5;record.kills=4;record.assists=3;record.deaths=2
 host.elapsed = 1.0
 var tower_key=host.city.tower_sites[0].id
 host.city.apply_building_health(tower_key,7250)
 var snapshot=host.network.make_snapshot()
 var visibility=load("res://scripts/network/battle_interest.gd").new()
 var filtered=visibility.select(snapshot,2,true)
 check(filtered.radar_contacts.size()==host.actors.size() and filtered.radar_contacts==snapshot.radar_contacts and visibility.select(snapshot,2,false).radar_contacts.is_empty(),"radar follows coarse map cadence")
 check(not filtered.has("authority_state") and filtered.standings[host.player.actor_id]==[1250.5,4,3,2],"public score counters survive guest interest filtering")
 var codec=load("res://scripts/network/battle_codec.gd")
 guest.network.apply_snapshot(codec.unpack(codec.pack(snapshot)))
 check(filtered.headquarters.get(tower_key)==7250 and guest.city.buildings[tower_key].hp==7250,"damaged turret survives snapshot filtering and guest decode")
 var mg=host.ground_defense
 var gun=mg.towers[0]
 var origin=mg.muzzle(gun)
 host.asset_effect(mg.weapon.muzzleEffects[0],origin,gun.yaw,false,false,{"shell_flash":1,"tower_shot":0})
 guest.network.apply_events(codec.unpack(codec.pack({"events":[host.network.events.back()]})).events)
 check(guest.ground_defense.rounds.size()==1 and guest.ground_defense.rounds[0].point.is_equal_approx(origin),"guest replays authoritative turret shot at exact muzzle")
 check(guest.radar.contacts==host.radar.contacts,"guest receives host team observations")
 var standings=guest.stats_for(guest.actors[host.player.actor_id])
 check(standings.points==1250.5 and standings.kills==4 and standings.assists==3 and standings.deaths==2,"guest scoreboard matches host")
 check(not guest.projectiles.is_empty() and guest.projectiles[0].weapon.projectile.scale==3.7,"projectile appearance survives owner loadout change")
 check(guest.actors[2].hp==target.hp and guest.actors[2].shield_hp==0,"damage and shield state replicate")
 check(guest.actors[2].boost_heat==38 and guest.actors[2].dp==200,"thruster and stagger state replicate")
 check(guest.actors[2].arsenal.lock_targets[0]==guest.actors[0] and guest.actors[2].arsenal.weapon_ready[0]==0.25 and guest.actors[2].arsenal.jobs.is_empty(),"weapon lock and cooldown replicate; incomplete remote jobs never execute locally")
 check(guest.actors[2].arsenal.reserves[0]==7 and guest.actors[2].supplying,"reserve ammunition and active supply tag replicate")
 check(guest.actors[2].clash.record.a==guest.actors[0] and guest.actors[2].clash.record.b==guest.actors[2],"clash opponent references resolve to replica actors")
 target.clash={}
 check(guest.player.owner_peer==2 and guest.player.pilot_label()=="Guest","local player binds by peer rather than team index")
 var old_hp=guest.actors[2].hp
 guest._physics_process(1)
 check(guest.actors[2].hp==old_hp and guest.ai_updates==0,"replica cannot advance authoritative simulation")
 check(not host.transport.submit_command(0,{"slot":{}}),"reject malformed weapon input")
 check(not host.transport.submit_command(0,{"aim":Vector2(INF,0)}),"reject nonfinite aim")
 target.hp=0;target.defeat_weapon={"id":"test_lethal","icon":"res://assets/test.png"};target.die(host.player)
 await physics_frame
 snapshot=host.network.make_snapshot();guest.network.apply_snapshot(codec.unpack(codec.pack(snapshot)))
 check(guest.actors[2].hp<=0 and guest.actors[2].respawn_remaining>0,"death and respawn timers replicate")
 check(guest.actors[2].defeat_weapon.get("id")=="test_lethal","lethal weapon identity replicates with death event")
 check(host.network.slot_ready[2][0]>host.elapsed,"authority enforces dead-slot cooldown")
 # The death event is terminal within its life, even if a pre-death snapshot arrives later.
 var stale=host.network.make_snapshot().duplicate(true)
 var hp_column=host.network.ACTOR_FIELDS.find("hp")
 for row in stale.actors:
  if int(row[0])==2:row[3][hp_column]=10000.0
 guest.network.apply_snapshot(codec.unpack(codec.pack(stale)))
 check(guest.player.hp<=0,"late living snapshot cannot undo death event")
 client.peer_id=1;host.network.owners.remote_age[target.actor_id]=0.0
 target.awaiting_deployment=false
 var death_before:float=target.death_age
 host._physics_process(0.5)
 check(target.death_age>death_before,"authority advances remote owner death timer")
 client.peer_id=2
 target.respawn_remaining=0;target.death_age=60
 var guest_cost:int=session.loadout_cost(roster[2].formation[1])
 session.room.unit_cost_limit=guest_cost-1
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0})})
 check(target.hp<=0,"authority rejects a unit over the per-unit COST cap")
 session.room.unit_cost_limit=0;session.room.formation_cost_limit=guest_cost*3
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":2,"base":0})})
 check(target.hp<=0,"authority rejects a budget-disabled formation slot")
 session.room.formation_cost_limit=0
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0})})
 check(target.hp>0 and target.entry_remaining>0,"authority redeploys eligible alternative slot")
 var point=host.control_points[0];point.owner=target.team
 target.hp=0;target.respawn_remaining=0;target.death_age=60
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0,"spawn_id":str(point.id)})})
 check(target.hp==0 and host.reinforcements.has(target.actor_id),"authority dispatches transport by owned point ID rather than stale list index")
 var flight:Dictionary=host.reinforcements[target.actor_id]
 var landing:Vector2=host.deployment_position(target.team,target.spawn_index,point)
 snapshot=host.network.make_snapshot()
 var routes_filter=preload("res://scripts/network/battle_interest.gd").new()
 check(routes_filter.select(snapshot,2,false).reinforcements.has(target.actor_id),"owner receives its transport in filtered snapshots")
 check(routes_filter.select(snapshot,1,false).reinforcements.is_empty(),"other players cannot see the route in filtered snapshots")
 guest.network.apply_snapshot(codec.unpack(codec.pack(snapshot)))
 check(guest.reinforcements.has(target.actor_id) and guest.reinforcements[target.actor_id].id==str(point.id),"in-flight trip replicated to owner")
 point.owner=1-target.team
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0})})
 host.elapsed=flight.start+flight.duration-0.1;host._step_reinforcements()
 check(target.hp==0,"second request cannot skip flight")
 host.elapsed+=0.11;host._step_reinforcements()
 check(target.hp>0 and target.position==landing and target.entry_remaining>0,"authority deploys after point loss using locked approach")
 target.hp=0;target.respawn_remaining=0;target.death_age=60;point.owner=1-target.team
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0,"spawn_id":str(point.id)})})
 check(target.hp==0,"authority rejects deployment after selected point is lost")
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":1,"base":0})})
 await physics_frame
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.actors[2].hp==target.hp and guest.actors[2].entry_remaining>0,"redeployment and drop state replicate")
 host.actors[0].configure(session.default_config("RX_75R"))
 var artillery:int=host.actors[0].model.weapons.find_custom(func(w):return w.has("mortar"))
 host.actors[0].arsenal.artillery_slot=artillery;host.actors[0].arsenal.artillery_age=2.4
 await physics_frame
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.actors[0].arsenal.artillery_slot==artillery and is_equal_approx(guest.actors[0].arsenal.artillery_age,2.4),"mortar slot and animation schedule replicate in additive metadata")
 guest.actors[0].visual.update_pose(0)
 check(guest.actors[0].visual.sprites.Mortar_Body.visible,"replica renders deployed mortar body")
 var mortar=host.actors[0].weapon_data(artillery).duplicate(true)
 var muzzle=host.actors[0].visual.muzzle_position(artillery)
 mortar.runtime_ground_target=muzzle+Vector2(2600,0)
 mortar.owner_event=77
 host.projectile_system.fire(host.actors[0],muzzle,Vector2.RIGHT,mortar)
 var shell=host.projectiles.back()
 guest.projectile_system.fire(guest.actors[0],muzzle,Vector2.RIGHT,mortar)
 check(guest.projectiles.back().destination==shell.destination,"guest prediction and host agree on scattered landing")
 var view_filter=load("res://scripts/network/battle_interest.gd").new()
 view_filter.view(2,Rect2(shell.destination-Vector2(320,180),Vector2(640,360)))
 var incoming=view_filter.select(host.network.make_snapshot(),2,false,true)
 check(incoming.shots.any(func(row):return row is Array and row[9]==shell.destination),"defender receives warning even with muzzle outside view")
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 var replicated=guest.projectiles.back()
 host.projectile_system.step(0.35)
 guest.projectile_system.step(0.35)
 check(guest.projectile_system.visual_position(replicated).is_equal_approx(host.projectile_system.visual_position(shell)) and replicated.direction.is_equal_approx(shell.direction),"replica advances the same mortar arc after snapshot")
 var pool_frame=host.network.make_snapshot()
 replicated.bolt_tint=Color.RED
 replicated.exhaust_offset=123.0
 replicated.straight_flight=true
 replicated.hit_actors[11]=true
 guest.network._restore_flights(pool_frame,false)
 check(replicated in guest.projectiles,"repeated flight samples reuse slots")
 check(replicated.hit_actors.is_empty() and not replicated.straight_flight and replicated.bolt_tint!=Color.RED and replicated.exhaust_offset!=123.0,"recycled remote flight clears contact and weapon art")
 # The unapplied repair remainder must survive a serialized host checkpoint.
 var ally=host.actors[3]
 var engineer=host.actors[2]
 var points_before:float=host.stats_for(engineer).points
 ally.hp=ally.attributes.hp-10000
 guest.actors[3].hp=ally.hp
 guest.repair_ally(guest.actors[2],guest.actors[3],10000)
 check(guest.actors[3].hp==ally.hp,"guest cannot grant itself a repair")
 host.repair_ally(engineer,ally,9950)
 check(host.stats_for(engineer).points==points_before,"no early repair points")
 var checkpoint:Dictionary=codec.unpack(codec.pack(host.network.make_snapshot()))
 host.match_stats.clear()
 host.network._restore_simulation(checkpoint)
 check(host.stats_for(engineer).get("repair_progress")==9950.0,"partial repair restored from host checkpoint")
 host.repair_ally(engineer,ally,10000)
 host.repair_ally(engineer,ally,10000)
 check(host.stats_for(engineer).points==points_before+50 and host.stats_for(engineer).get("repair_progress")==0.0,"pay once for effective repair across handoff")
 check(host.economy.accounts[engineer.actor_id].income==points_before+50,"repair pays matching budget")
 ally.hp-=10000
 ally.parked_by=engineer.actor_id
 host.repair_ally(engineer,ally,10000)
 ally.parked_by=-1
 check(host.stats_for(engineer).points==points_before+50 and ally.hp==ally.attributes.hp,"own parked machine can be repaired but earns no points")
 # The two additional faction slots are host-resolved even when the guest
 # has no matching trainer in their personal roster.
 check(host.network._deployment_config(1,6).unit=="RGM_79T","federation trainer available on host")
 var before_loan=host.economy.balance(target.actor_id)
 target.hp=0;target.respawn_remaining=0;target.death_age=60
 host.network.receive({"type":"battle_deploy","peer":2,"data":codec.pack({"slot":7,"base":0})})
 check(target.hp>0 and target.config.unit=="MS_06T" and host.economy.balance(target.actor_id)==before_loan,"guest can deploy the last trainer for free")
 await physics_frame
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.network.active_slots[2]==7 and guest.network.slot_ready[2].size()==8 and guest.player.config.unit=="MS_06T","guest receives trainer and eight cooldowns")
 host.gauge=[0,1000];host.finish_match()
 await physics_frame
 guest.network.apply_snapshot(codec.unpack(codec.pack(host.network.make_snapshot())))
 check(guest.ended and session.last_result.winner==1,"authoritative result reaches replica")
 guest.network.interest_ids.clear();guest.network.targets.clear()
 var hidden_clock:float=guest.actors[0].visual.clock
 guest.network.present(0.05)
 check(guest.actors[0].visual.clock==hidden_clock,"far replicas skip visual pose clock work until re-entry snapshot")
 host.queue_free();guest.queue_free();client.battle={};await process_frame
 print("NETWORK STATE ",checks," checks, ",failures," failures")
 quit(1 if failures else 0)
