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
func check_full_boost(a,session):
 var backend="C# "
 a.configure(session.default_config("MS_11"))
 a.order_boost=false;a.in_space=false;a.entry_remaining=0;a.boost_heat=8.0
 start(a)
 var full_boost:Dictionary=a.abilities.active
 check(a.abilities.remaining==15 and a.abilities.speed_multiplier()==1 and a.boost_heat==8.0,backend+"15 s full boost without refill or extra speed")
 a.order_system=false;a.order_boost=true;a.motor.step(0.1)
 check(is_equal_approx(a.boost_heat,8.0+0.5*(a.motor.boost_start_use+0.1*a.motor.boost_use)),backend+"half ignition and sustained consumption")
 a.in_space=true
 var before:float=a.boost_heat
 a.motor.step(0.1)
 check(is_equal_approx(a.boost_heat-before,0.5*0.75*0.1*a.motor.boost_use),backend+"space modifier stacks with full boost")
 a.in_space=false;a.boost_heat=a.motor.boost_capacity-0.01;a.motor.step(0.1)
 check(a.boost_exhausted and not a.boosting,backend+"full boost can overheat")
 a.order_boost=false
 before=a.boost_heat
 a.motor.step(0.1)
 check(is_equal_approx(before-a.boost_heat,a.motor.boost_overheat_recover*0.125),backend+"full boost overheat recovery x1.25")
 a.boost_exhausted=false
 before=a.boost_heat
 a.motor.step(0.1)
 check(is_equal_approx(before-a.boost_heat,a.motor.boost_recover*0.125),backend+"full boost recovery x1.25")
 a.abilities.step(15.0)
 check(a.abilities.active.is_empty() and a.abilities.cooldown==90,backend+"full boost expires on time")
 before=a.boost_heat
 a.motor.step(0.1)
 check(is_equal_approx(before-a.boost_heat,a.motor.boost_recover*0.1),backend+"normal recovery after full boost")
 a.configure(session.default_config("RGM_79"))
 a.entry_remaining=0;a.boost_heat=5;a.order_boost=true
 check(a.abilities.try_evade(),backend+"evade while boost pressed")
 a.motor.step(0.1)
 check(a.boost_heat==130 and not a.boost_exhausted,backend+"roll costs 125 without extra ignition")
 a.restore();a.entry_remaining=0;a.boost_heat=a.motor.boost_capacity-125
 check(a.abilities.try_evade() and a.boost_exhausted,backend+"exactly empty roll overheats")
 a.restore();a.entry_remaining=0;a.boost_heat=a.motor.boost_capacity-15
 check(a.abilities.try_evade() and a.boost_heat==a.motor.boost_capacity and a.boost_exhausted,backend+"low fuel roll clamps consumption and overheats")
 a.restore();a.entry_remaining=0;a.order_boost=false
 a.abilities.active=full_boost
 check(a.abilities.try_evade() and a.boost_heat==125 and not a.boost_exhausted,backend+"full boost does not discount evasion")
 a.restore();a.entry_remaining=0;a.abilities.active=full_boost;a.boost_heat=a.motor.boost_capacity-75
 check(a.abilities.try_evade() and a.boost_exhausted and a.boost_heat==a.motor.boost_capacity,backend+"full boost still overheats on low fuel roll")
func key_step(screen,code:Key,pressed:bool):
 var key:=InputEventKey.new()
 key.physical_keycode=code
 key.pressed=pressed
 Input.parse_input_event(key)
 Input.flush_buffered_events()
 screen._physics_process(1.0/60)
 var w=screen.world
 var player=w.player
 w._apply_command(player,w.commands[player.actor_id])
 w.commands.clear()

func run():
 root.size=Vector2i(1280,720)
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var screen=load("res://scenes/battle/battle_screen.tscn").instantiate();root.add_child(screen)
 screen.set_process(false);screen.set_physics_process(false);screen.intro_remaining=0;screen.deploying=false
 var world=screen.world;world.set_physics_process(false);world.suspended=false
 var a=world.player;var enemy=world.actors[1]
 a.set_deployment_pending(false);enemy.set_deployment_pending(false)
 check_full_boost(a,session)
 a.feedback.connect(func(_actor,event,_details):events.append(event))
 a.configure(session.default_config("RX_79_BD_1"));a.invulnerable=0;a.entry_remaining=0
 var base_textures:Dictionary=a.model.unit.materials.textures.duplicate(true)
 a.hp=a.attributes.hp*0.15;start(a)
 check(a.abilities.active.is_empty(),"EXAM requires HP strictly above fifteen percent")
 a.order_system=false;a.abilities.step(0.01);a.hp=a.attributes.hp*0.5
 a.order_system=true;a.abilities.step(0.6)
 var startup=screen.hud.get_node("SystemStatus")
 startup._process(0)
 check(startup.visible and startup.get_node("Name").text.ends_with("START") and is_equal_approx(startup.get_node("Progress").value,60.0),"startup shows the system label and charge")
 check(startup.get_node("Progress").get_rect()==startup.get_node("Name").get_rect(),"startup text centered inside progress bar")
 a.stun_remaining=0.5;a.abilities.step(0.01)
 check(a.abilities.charge==0,"stun interrupts startup hold")
 a.stun_remaining=0;a.abilities.step(0.5)
 check(a.abilities.active.is_empty(),"interrupted hold cannot resume from previous progress")
 a.order_system=false;a.abilities.step(0.01);start(a)
 check(a.abilities.active.get("id","")=="EXAM","EXAM starts after one continuous second")
 check(is_equal_approx(a.hp,a.attributes.hp*0.75),"EXAM restores twenty five percent maximum HP once")
 check(a.model.unit.materials.textures!=base_textures,"EXAM form textures applied")
 check(a.abilities.attack_bonus("shooting")==25 and a.abilities.attack_bonus("melee")==25 and a.abilities.speed_multiplier()==1,"EXAM adds damage without multiplying walking speed")
 enemy.invulnerable=0;enemy.shield_hp=0;enemy.guarding=false;enemy.model=enemy.model.duplicate(true);enemy.model.unit.defenses={}
 var hp:float=enemy.hp
 enemy.apply_weapon_hit({"type":"shell","areaDamage":true,"damageComponents":{"shell":1000}},a.position,a)
 var expected:float=roundf(1000*(1+(float(a.model.unit.get("attackBonuses",{}).get("shooting",0))+float(a.model.unit.attackBonuses.shell)+25)/100))
 check(is_equal_approx(hp-enemy.hp,expected),"EXAM form damage is applied exactly once")
 check(events.count("systemStart")==1,"one startup event for sound and presentation")
 a.abilities.step(1)
 check(is_equal_approx(a.hp,a.attributes.hp*0.735),"EXAM drains one point five percent HP per second")
 a.abilities.age=0.3;a.visual.update_pose(0)
 check(a.visual.current_pose==a.visual.pose_for("Common_System_A",0.3,false),"system startup uses original skeleton animation")
 screen._process(0.11);var panel=screen.hud.get_node("SystemStatus");panel._process(0)
 check(not panel.visible,"active system hides the central startup bar")
 var scores=screen.hud.get_node("ScorePopup").get_rect()
 check(panel.get_rect().end.y<scores.position.y and panel.size.y>=28,"larger system timer above score rows")
 check(is_equal_approx(screen.hud.get_node("Vitals").position.y-scores.end.y,10.0),"score rows leave a gap above durability")
 check(world.system_ground_fx.ground_pass and world.system_ground_fx.z_index==0,"system ground glow renders above terrain")
 check(a.abilities.remaining==44 and is_equal_approx(a.weapon_data(a.model.main_slots[0]).meleeSpeed,1.35) and is_equal_approx(a.arsenal.plans[a.model.main_slots[1]].shooting_speed,1.35),"EXAM lasts 45s and accelerates both weapon types by 35%")
 a.hp=a.attributes.hp*0.105;a.abilities.step(1)
 check(a.abilities.active.is_empty() and is_equal_approx(a.hp,a.attributes.hp*0.1),"low HP ends overdrive at ten percent")
 check(a.stun_remaining==1 and a.visual.state_clip=="Common_Stun","overdrive shutdown applies stun pose")
 check(a.model.unit.materials.textures==base_textures,"shutdown restores original textures")
 check(a.abilities.cooldown<0,"EXAM needs parts service even after early shutdown")
 a.dp=500;a.health.step(1.1);check(a.dp==0 and a.visual.state_clip=="","shutdown stun clears DP and animation on recovery")
 a.hp=a.attributes.hp
 a.order_system=false;a.abilities.step(180)
 check(not a.abilities.can_start(a.abilities.primary_system) and a.abilities.cooldown<0,"ordinary healing and elapsed time do not rearm EXAM")
 a.state_kernel.complete_system_repair()
 check(a.abilities.can_start(a.abilities.primary_system),"parts service rearms EXAM")
 a.configure(session.default_config("RX_80PR_GroundType"));a.order_system=false;a.order_boost_system=false
 check(a.abilities.boost_system.is_empty() and a.abilities.primary_system.id=="HADES","ground Pale Rider only offers HADES")
 start(a);check(a.abilities.active.get("id","")=="HADES","shared input selects HADES")
 check(a.abilities.remaining==30 and a.abilities.speed_multiplier()==1 and a.abilities.attack_bonus("shooting")==25 and a.abilities.attack_bonus("melee")==25,"HADES adds damage for 30s without multiplying walking speed")
 a.hp=a.attributes.hp*0.105;a.abilities.step(1)
 check(a.abilities.active.is_empty() and a.abilities.cooldown==90,"HADES starts 90s cooldown on early shutdown")
 a.state_kernel.complete_system_repair()
 check(a.abilities.cooldown==90,"parts service cannot skip HADES cooldown")
 a.stun_remaining=0;a.hp=a.attributes.hp;a.order_system=false;a.abilities.step(89.99)
 check(not a.abilities.can_start(a.abilities.primary_system),"HADES remains locked before 90 seconds")
 a.abilities.step(0.02);start(a)
 check(a.abilities.remaining==30,"HADES activates again after the full cooldown")
 a.configure(session.default_config("MS_11"));a.order_system=false;a.order_boost_system=false;start(a)
 check(a.abilities.active.get("type","")=="fullboost","shared input selects full boost on Act Zaku")
 check(a.abilities.attack_bonus("shooting")==0,"full boost does not inherit HADES damage bonus")
 var icon=screen.hud.get_node("Vitals/Skills/System")
 icon.refresh(a,0.01)
 check(not icon.get_global_rect().intersects(screen.primary_card.get_global_rect()),"system icon clears primary weapon")
 check(icon.icon!=null and icon.active and not icon.cooling and icon.caption==str(ceili(a.abilities.remaining)),"active system uses actual icon")
 var full_cd=a.abilities.cooldown
 var full_time=a.abilities.remaining
 a.abilities.finish_system()
 a.abilities.cooldown=45
 icon.refresh(a,0.01)
 check(icon.cooling and icon.caption=="45" and is_equal_approx(icon.fraction,0.5),"half cooldown mask")
 a.abilities.cooldown=0
 icon.refresh(a,0.01)
 check(icon.caption=="OK" and icon.flash>0 and icon.fraction==0,"ready flashes on expiry")
 icon.refresh(a,0.5)
 check(icon.flash==0 and icon.caption=="OK","flash ends once")
 a.abilities.active=a.abilities.system_spec()
 a.abilities.cooldown=full_cd
 a.abilities.remaining=full_time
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
 a.clash.clear();a.configure(session.default_config("EMS_10"));a.order_boost=false;start(a)
 a.abilities.active={};a.abilities.detonation_remaining=0.01;a.abilities.update_system(0.02)
 check(a.hp==0,"cleared display state cannot cancel armed detonation")
 a.configure(session.default_config("MS_11"));world.submit_command(a.actor_id,{"boost_system":true});world._apply_command(a,world.commands[a.actor_id])
 check(a.order_boost_system,"secondary system input passes authoritative transport")
 screen.touch_mode=false;screen._process(0.11)
 check(not screen.hud.get_node("Abilities/System").visible,"desktop system hint is hidden")
 screen.touch_mode=true;screen._process(0.11)
 check(screen.hud.get_node("Abilities/System").visible and "全力推进" in screen.hud.get_node("Abilities/System").text,"shared system button exposes actual skill")
 a.configure(session.default_config("RX_79_BD_1"));a.hp=a.attributes.hp*0.5;a.order_system=false;a.order_boost_system=false;a.order_boost=false;enemy.restore();a.position=Vector2(1900,3400);enemy.position=Vector2(2700,3400);world.spatial.rebuild(world.actors);world.ai.memory.clear()
 for i in range(70):
  world.ai.think(a);world._apply_command(a,world.commands[a.actor_id]);a.abilities.step(1.0/60);a.arsenal.step(1.0/60)
 check(a.abilities.active.get("id","")=="EXAM","AI reserves uninterrupted hold window and activates EXAM")
 check(screen.hud.get_node("Abilities").position.y>=200,"skill buttons sit below minimap")
 # Self-destruction above reopened the deployment screen. Resume a live sortie for keyboard input.
 screen.touch_mode=false;screen.deploying=false;screen.deployment.hide();world.suspended=false
 world.commands.clear()
 for unit in ["RX_80PR_GroundType","MS_11","EMS_10"]:
  a.configure(session.default_config(unit));a.entry_remaining=0
  key_step(screen,KEY_H,true)
  check(not a.order_system and not a.order_boost_system,"H no longer activates systems")
  key_step(screen,KEY_H,false)
  key_step(screen,KEY_F,true)
  for i in 60:a.abilities.step(1.0/60)
  check(a.abilities.active.get("type","")=={"RX_80PR_GroundType":"overdrive","MS_11":"fullboost","EMS_10":"overboost"}[unit],"F activates the equipped system on "+unit)
  key_step(screen,KEY_F,false)
 for unit in ["MS_07H","MS_06V"]:
  a.configure(session.default_config(unit));a.entry_remaining=0
  key_step(screen,KEY_B,true)
  check(not a.order_flight and not a.order_transform,"B no longer changes form")
  key_step(screen,KEY_B,false)
  key_step(screen,KEY_T,true)
  check(a.order_flight != a.order_transform,"T issues one action")
  a.abilities.step(0.016)
  check(a.abilities.flying if unit=="MS_07H" else a.abilities.transformed,"T changes mode on "+unit)
  key_step(screen,KEY_T,false)
 var pad=root.get_node("Gamepad")
 var button:=InputEventJoypadButton.new()
 button.device=4
 for unit in ["RX_80PR_GroundType","MS_11","EMS_10","MS_07H","MS_06V"]:
  a.configure(session.default_config(unit));a.entry_remaining=0
  var use_form:bool=unit in ["MS_07H","MS_06V"]
  button.button_index=JOY_BUTTON_DPAD_RIGHT if use_form else JOY_BUTTON_DPAD_UP
  button.pressed=true;pad.capture(button)
  screen._physics_process(1.0/60)
  var cmd:Dictionary=world.commands[a.actor_id]
  world._apply_command(a,cmd)
  world.commands.clear()
  if use_form:
   check(a.order_flight==(unit=="MS_07H") and a.order_transform==(unit=="MS_06V"),"D-pad right selects flight or transform on "+unit)
  else:
   for i in 60:a.abilities.step(1.0/60)
   check(not a.order_boost_system and a.abilities.active.get("type","")=={"RX_80PR_GroundType":"overdrive","MS_11":"fullboost","EMS_10":"overboost"}[unit],"D-pad up activates equipped system on "+unit)
  button.pressed=false;pad.capture(button)
 pad.reset()
 screen.queue_free();await process_frame;await process_frame
 print("SYSTEMS ",checks," checks, ",failures," failures");quit(1 if failures else 0)
