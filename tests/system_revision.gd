extends SceneTree
var failures:=0
var checks:=0
var events: Array=[]
func _initialize():call_deferred("run")
func check(value,title):
 checks+=1;print("PASS: " if value else "FAIL: ",title)
 if not value:failures+=1
func start(a,boost:=false):
 a.order_system=not boost;a.order_boost_system=boost
 for i in range(60):a.abilities.step(1.0/60)
func run():
 root.size=Vector2i(1280,720)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false);screen.intro_remaining=0;screen.deploying=false
 var world=screen.world;world.set_physics_process(false);world.suspended=false
 var a=world.player;var enemy=world.actors[1]
 a.feedback.connect(func(_actor,event,_details):events.append(event))
 a.configure(session.default_config("RX_79_BD_1"));a.invulnerable=0;a.entry_remaining=0
 var base_textures:Dictionary=a.model.unit.materials.textures.duplicate(true)
 a.hp=a.attributes.hp*0.15;start(a)
 check(a.abilities.active.is_empty(),"EXAM requires HP strictly above fifteen percent")
 a.order_system=false;a.abilities.step(0.01);a.hp=a.attributes.hp*0.5
 a.order_system=true;a.abilities.step(0.6);a.stun_remaining=0.5;a.abilities.step(0.01)
 check(a.abilities.charge==0,"stun interrupts startup hold")
 a.stun_remaining=0;a.abilities.step(0.5)
 check(a.abilities.active.is_empty(),"interrupted hold cannot resume from previous progress")
 a.order_system=false;a.abilities.step(0.01);start(a)
 check(a.abilities.active.get("id","")=="EXAM","EXAM starts after one continuous second")
 check(is_equal_approx(a.hp,a.attributes.hp*0.75),"EXAM restores twenty five percent maximum HP once")
 check(a.model.unit.materials.textures!=base_textures,"EXAM form textures applied")
 check(is_equal_approx(a.abilities.attack_bonus("shooting"),30) and a.abilities.speed_multiplier()>1.3,"EXAM damage and movement modifiers live")
 enemy.invulnerable=0;enemy.shield_hp=0;enemy.guarding=false;enemy.model=enemy.model.duplicate(true);enemy.model.unit.defenses={}
 var hp:float=enemy.hp
 enemy.apply_weapon_hit({"type":"shell","areaDamage":true,"damageComponents":{"shell":1000}},a.position,a)
 var expected:float=roundf(1000*(1+(float(a.model.unit.get("attackBonuses",{}).get("shooting",0))+30)/100))
 check(is_equal_approx(hp-enemy.hp,expected),"EXAM bonus reaches actual weapon damage resolution")
 check(events.count("systemStart")==1,"one startup event for sound and presentation")
 a.abilities.step(1)
 check(is_equal_approx(a.hp,a.attributes.hp*0.735),"EXAM drains one point five percent HP per second")
 a.abilities.age=0.3;a.visual.update_pose(0)
 check(a.visual.current_pose==a.visual.pose_for("Common_System_A",0.3,false),"system startup uses original skeleton animation")
 screen._process(0.11);var panel=screen.hud.get_node("SystemStatus");panel._process(0)
 check(panel.visible and "EXAM" in panel.get_node("Name").text,"system countdown HUD connected")
 check(world.system_ground_fx.ground_pass and world.system_ground_fx.z_index==0,"system ground glow renders above terrain")
 var cd:float=a.abilities.cooldown;a.hp=a.attributes.hp*0.105;a.abilities.step(1)
 check(a.abilities.active.is_empty() and is_equal_approx(a.hp,a.attributes.hp*0.1),"low HP ends overdrive at ten percent")
 check(a.stun_remaining==1 and a.visual.state_clip=="Common_Stun","overdrive shutdown applies stun pose")
 check(a.model.unit.materials.textures==base_textures,"shutdown restores original textures")
 check(is_equal_approx(a.abilities.cooldown,cd-1),"early shutdown retains original scheduled cooldown")
 a.dp=500;a.health.step(1.1);check(a.dp==0 and a.visual.state_clip=="","shutdown stun clears DP and animation on recovery")
 a.configure(session.default_config("RX_80PR_GroundType"));a.order_system=false;a.order_boost_system=false;a.energy=99
 start(a,true);check(a.abilities.active.get("type","")=="fullboost","H full boost has no EN requirement")
 a.configure(session.default_config("RX_80PR_GroundType"));a.order_system=false;a.order_boost_system=false;a.energy=500;start(a,true)
 check(a.abilities.active.get("type","")=="fullboost" and is_equal_approx(a.energy,500),"H selects full boost instead of HADES without EN consumption")
 check(a.abilities.attack_bonus("shooting")==0,"full boost does not inherit HADES damage bonus")
 a.hp=a.attributes.hp*0.05;a.abilities.step(0.1)
 check(is_equal_approx(a.hp,a.attributes.hp*0.05),"non draining system never heals low HP to ten percent")
 a.abilities.remaining=0.01;a.abilities.step(0.02)
 check(a.abilities.active.is_empty() and a.stun_remaining==0,"full boost expiry has no EXAM shutdown stun")
 a.configure(session.default_config("RX_80PR"));a.order_boost_system=false;start(a)
 var hp_before:float=a.hp;a.abilities.step(1)
 check(is_equal_approx(hp_before-a.hp,a.attributes.hp*0.02),"HADES uses two percent HP drain")
 a.die(enemy);check(a.abilities.active.is_empty() and a.abilities.detonation_remaining<0,"death clears system and pending detonation")
 a.configure(session.default_config("EMS_10"));a.order_boost_system=false;a.invulnerable=0;enemy.invulnerable=0;enemy.shield_hp=0
 a.position=Vector2(2500,2500);enemy.position=a.position+Vector2(50,0);world.spatial.rebuild(world.actors)
 start(a);check(a.abilities.detonation_remaining==15,"Zudah arms independent fifteen second detonation")
 a.boost_heat=float(a.model.unit.boostCapacity);a.boosting=true;a.order_boost=true;a.motor.step(0.01)
 check(a.boost_exhausted and not a.boosting,"self destruct overboost is not unlimited fuel")
 a.abilities.detonation_remaining=0.02;a.clash={"opponent":enemy};var before:float=enemy.hp
 a.tick(0.03)
 check(a.hp==0 and enemy.hp<before,"Zudah self destruct expires even during melee suppression")
 var count:int=events.count("selfDestruct");a.tick(0.1)
 check(events.count("selfDestruct")==count,"self destruct cannot fire twice")
 a.configure(session.default_config("EMS_10"));a.clash.clear();a.order_boost=false;start(a)
 a.abilities.active={};a.abilities.detonation_remaining=0.01;a.abilities.update_system(0.02)
 check(a.hp==0,"cleared display state cannot cancel armed detonation")
 a.configure(session.default_config("RX_80PR_GroundType"));world.submit_command(a.actor_id,{"boost_system":true});world._apply_command(a,world.commands[a.actor_id])
 check(a.order_boost_system,"secondary system input passes authoritative transport")
 screen.touch_mode=false;screen._process(0.11)
 check(not screen.hud.get_node("Abilities/BoostSystem").visible,"desktop boost-system hint is hidden")
 screen.touch_mode=true;screen._process(0.11)
 check(screen.hud.get_node("Abilities/BoostSystem").visible and "全力推进" in screen.hud.get_node("Abilities/BoostSystem").text,"secondary system button exposes actual skill")
 a.configure(session.default_config("RX_79_BD_1"));a.hp=a.attributes.hp*0.5;a.order_system=false;a.order_boost_system=false;a.order_boost=false;enemy.restore();a.position=Vector2(1900,3400);enemy.position=Vector2(2700,3400);world.spatial.rebuild(world.actors);world.ai.memory.clear()
 for i in range(70):
  world.ai.think(a);world._apply_command(a,world.commands[a.actor_id]);a.abilities.step(1.0/60);a.arsenal.step(1.0/60)
 check(a.abilities.active.get("id","")=="EXAM","AI reserves uninterrupted hold window and activates EXAM")
 check(screen.hud.get_node("Abilities").position.y>=200,"skill buttons sit below minimap")
 screen.queue_free();await process_frame;await process_frame
 print("SYSTEMS ",checks," checks, ",failures," failures");quit(1 if failures else 0)
