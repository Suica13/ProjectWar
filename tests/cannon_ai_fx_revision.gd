extends SceneTree
var failures := 0
var shots := 0
func _initialize(): call_deferred("run")
func check(ok,title):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok: failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false)
 var a=world.player;var b=world.actors[1];a.is_player=false
 a.configure(session.default_config("RGM_79"));a.model=a.model.duplicate(true)
 var gun:Dictionary=a.weapon_data(1).duplicate(true)
 gun.template="test_autocannon";gun.type="shell";gun.parameters={"kind":"cannon"};gun.id="test_gun_a";gun.damage=1000;gun.fireMode="auto";gun.chargeSeconds=0;gun.lockSeconds=0;gun.heat=null;gun.combos=[];gun.tuning={"magazine":100,"range":1200,"speed":1000,"interval":0.5,"switchTime":0.35,"reload":1.0}
 a.model.weapons=[gun,gun.duplicate(true)];a.model.weapons[1].id="test_gun_b";a.model.weapons[1].damage=1300
 a.model.main_slots=[0,1];a.model.secondary_slots=[];a.weapon_ids=["test_gun_a","test_gun_b"];a.slot=0;a.secondary_slot=-1;a.arsenal.reset()
 # Off-map isolated fixture avoids city collision; no movement simulation in this test.
 a.position=Vector2(-2000,-2000);b.position=a.position+Vector2(500,0);a.facing=0;a.invulnerable=0;b.invulnerable=0;a.awaiting_deployment=false;b.awaiting_deployment=false
 world.spatial.rebuild(world.actors)
 a.fired.connect(func(_a,_b,_c,_w):shots+=1)
 var switches=0;var previous:int=a.slot
 for i in range(600):
  world.elapsed+=1.0/60
  if i%3==0:
   world.ai.think(a)
   if world.commands.has(a.actor_id):world._apply_command(a,world.commands[a.actor_id]);world.commands.erase(a.actor_id)
  a.arsenal.step(1.0/60)
  if a.slot!=previous:switches+=1;previous=a.slot
 check(shots>=10,"AI fires repeatedly instead of switching forever: "+str(shots))
 check(switches<=3,"AI weapon selection remains stable: "+str(switches))
 a.arsenal.weapon_ready.fill(0);a.arsenal.reloads.fill(0);a.ammo[a.slot]=0;a.arsenal.reserves[a.slot]=0;world.elapsed+=2
 world.ai.think(a);world._apply_command(a,world.commands[a.actor_id])
 check(a.slot==0,"AI can switch away from a truly depleted weapon")
 var system=world.projectile_system
 var shell={"position":Vector2(400,400),"direction":Vector2.RIGHT,"elevation":1.0,"age":0.5,"life":0.5,"flight":1.0,"ground":true,"weapon":{"category":"cannon","projectile":{"rotation":0},"parameters":{"kind":"cannon"}}}
 check(system.visual_position(shell)==Vector2(400,399),"ordinary cannon has no artificial arc")
 shell.weapon.parameters.kind="grenade"
 check(system.visual_position(shell).y<350,"grenades retain their own arc")
 shell.weapon.parameters.kind="cannon"
 shell.weapon.mortar={"delay":1};shell.start=shell.position
 for offset in [Vector2(600,0),Vector2(-600,0),Vector2(0,-1200),Vector2(0,3200),Vector2.ZERO]:
  shell.destination=shell.start+offset
  var round_shot=system.Shot.from_record(shell)
  system._place_mortar(round_shot)
  var midpoint:Vector2=shell.start.lerp(shell.destination,0.5)-Vector2.DOWN*0.5
  check(system.visual_position(round_shot).is_equal_approx(midpoint+Vector2.UP*11.25) and is_equal_approx(round_shot.elevation,11.75),"one-second mortar rises under gravity in any direction "+str(offset))
  round_shot.life=0;round_shot.age=1.01
  system._place_mortar(round_shot)
  check(system.visual_position(round_shot)==shell.destination and is_finite(system.visual_angle(round_shot)),"mortar reaches exact impact location "+str(offset))
 session.settings.particles=false;world.propulsion_fx.step(0.1)
 check(world.propulsion_fx.trails.is_empty(),"disabled particles do not keep emitting invisible trails")
 check(world.propulsion_fx.batch.instance_count==500 + 64 * 24,"propulsion batch has bounded instance capacity")
 world.queue_free();await process_frame
 print("CANNON AI FX failures=",failures);quit(failures)
