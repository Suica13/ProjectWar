extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var lobby=root.get_node("LobbyClient")
 var session=root.get_node("Session")
 var config=session.default_config("RGM_79")
 var formation=[config,config,config,config]
 lobby.battle={"id":901,"authority":1,"members":[{"id":1,"team":0,"name":"Host","formation":formation},{"id":2,"team":1,"name":"Guest","formation":formation}],"room":{"map":"DENSE_FOREST","duration":180},"capacity":2,"seed":1}
 lobby.peer_id=1;load("res://scripts/network/online_battle.gd").configure_session()
 var host=load("res://scripts/battle_world.gd").new();root.add_child(host);host.set_physics_process(false);host.network.set_physics_process(false);host.network.phase="playing";host.suspended=false
 lobby.peer_id=2;load("res://scripts/network/online_battle.gd").configure_session()
 var guest=load("res://scripts/battle_world.gd").new();root.add_child(guest);guest.set_physics_process(false);guest.set_process(false);guest.network.set_physics_process(false);guest.network.phase="playing";guest.suspended=false;guest.network.owners.initialized=true
 var shooter=guest.player;var victim=guest.actors[0]
 shooter.set_deployment_pending(false);victim.set_deployment_pending(false)
 shooter.position=Vector2(1000,1000);victim.position=Vector2(1400,1000)
 shooter.entry_remaining=0;victim.entry_remaining=0;victim.hp=victim.attributes.hp;victim.invulnerable=0
 guest.network.interest_ids={0:true,1:true}

 var grenade:Dictionary={}
 for w in shooter.model.weapons:
  if w.get("parameters",{}).get("kind","")=="grenade":grenade=w.duplicate(true);break
 grenade.runtime_ground_target=Vector2(4500,3000)
 grenade.runtime_throw_origin=Vector2(4000,3000)
 host.projectile_system.rng.seed=123;guest.projectile_system.rng.seed=123
 host.projectile_system.fire(host.player,Vector2(4000,3000),Vector2.RIGHT,grenade)
 guest.projectile_system.fire(shooter,Vector2(4000,3000),Vector2.RIGHT,grenade)
 var hp=host.projectiles.back();var gp=guest.projectiles.back()
 for i in range(40):
  host.projectile_system.step(1.0/60);guest.projectile_system.step(1.0/60)
 check(hp.position.is_equal_approx(gp.position) and is_equal_approx(hp.life,gp.life),"online and offline grenade trajectories and fuses match")
 check(host.projectile_system.visual_position(hp).is_equal_approx(guest.projectile_system.visual_position(gp)),"grenade bounce presentation matches")
 host.projectiles.clear();guest.projectiles.clear()
 var missile=grenade.duplicate(true)
 missile.parameters.kind="missile";missile.projectile.groundTarget=false;missile.projectile.trackingSeconds=5.0;missile.projectile.homingTurnRate=3.0
 missile.guidance_target=host.actors[1]
 host.actors[1].position=Vector2(4500,3500);host.actors[1].hp=1000
 host.projectile_system.fire(host.player,Vector2(4000,3000),Vector2.RIGHT,missile)
 var snapshot=host.network.make_snapshot()
 guest.network.apply_snapshot(snapshot)
 check(not guest.projectiles.is_empty() and guest.projectiles[0].target==guest.actors[1],"remote missile restores guidance target from snapshot")
 if not guest.projectiles.is_empty():
  var remote=guest.projectiles[0];var before:Vector2=remote.direction
  guest.projectile_system.step(0.05)
  check(not remote.direction.is_equal_approx(before),"remote missile follows shared homing integrator")
 guest.network.phase="playing";guest.network.owners.initialized=true;guest.network.interest_ids[shooter.actor_id]=true;shooter.set_deployment_pending(false);shooter.hp=1000;shooter.entry_remaining=0
 shooter.abilities.evasion=0.5;guest.network.target_age=0.12
 shooter.position=Vector2(1000,1000);guest.camera.position=shooter.position
 guest.network.present(0.016)
 check(is_equal_approx(shooter.visual.rotation,shooter.facing+shooter.abilities.evasion_rotation()),"local evasion does not add snapshot age")
 var preview=load("res://scripts/ui/unit_preview.gd").new();preview.config=session.default_config("RGM_79");preview.size=Vector2(320,200);root.add_child(preview)
 var standing:Dictionary=preview.visual.current_pose.duplicate(true)
 preview.configure(session.default_config("RX_75"));preview.configure(session.default_config("RGM_79"));preview.fit()
 check(preview.visual.current_pose==standing and is_equal_approx(preview.visual.rotation,PI/2),"preview standing pose resets across tank and mobile suit changes")
 var row=load("res://scenes/battle/components/kill_feed_row.tscn").instantiate();root.add_child(row)
 check(row.get_node("Attacker").get_minimum_size().x>0 and row.get_node("Victim").get_minimum_size().x>0,"both kill-feed names have visible width")
 var base:Dictionary={}
 for b in host.city.buildings.values():
  if b.headquarters and b.owner!=host.player.team:base=b;break
 check(not base.is_empty() and is_equal_approx(base.max_hp,50000*maxi(1,maxi(session.room_count(0),session.room_count(1)))),"HQ durability retains team-scaled physical health")
 if not base.is_empty():
  var before_hp:float=base.hp
  var hit={"type":"shell","damageComponents":{"shell":1000}}
  var bonus:float=float(host.player.model.unit.get("attackBonuses",{}).get("shooting",0))+host.player.abilities.attack_bonus("shooting")
  host.city.damage_building(base.body,hit,host.player)
  bonus+=float(host.player.model.unit.get("attackBonuses",{}).get("shell",0))
  check(is_equal_approx(before_hp-base.hp,500*(1+bonus/100)),"HQ applies 50 percent final damage reduction")
 preview.queue_free();row.queue_free();host.queue_free();guest.queue_free();lobby.battle={};await process_frame
 print("ONLINE PARITY failures=",failures);quit(failures)
