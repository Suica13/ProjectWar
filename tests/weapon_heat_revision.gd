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
 var a=world.player;a.configure(session.default_config("RGM_79"));a.model=a.model.duplicate(true)
 var gun:Dictionary=a.weapon_data(1).duplicate(true)
 gun.template="test_burst";gun.ammoCapacity=3;gun.heat=null;gun.combos=[];gun.chargeSeconds=0;gun.lockSeconds=0;gun.fireMode="burst";gun.burst={"count":3,"interval":0.05};gun.tuning.interval=0.3;gun.tuning.magazine=3;gun.tuning.reload=0.2
 gun.projectile.scopedSpreadAngle=1;gun.projectile.spreadAngle=15
 a.model.weapons=[gun];a.model.main_slots=[0];a.model.secondary_slots=[];a.slot=0;a.secondary_slot=-1;a.weapon_ids=[gun.id];a.arsenal.reset();a.stun_remaining=0;a.guarding=false
 a.order_scoped=true
 check(a.arsenal.trigger(0),"scoped shot accepted")
 check(a.arsenal.jobs[0].payload.projectile.spreadAngle==1,"scope applies weapon scoped spread")
 check(gun.projectile.spreadAngle==15,"scoped spread does not mutate the shared weapon")
 a.arsenal.jobs.clear();a.arsenal.weapon_ready[0]=0;a.order_scoped=false;a.order_fire=true
 var starting:int=a.arsenal.reserves[0]
 for i in range(120):a.arsenal.step(1.0/60)
 check(a.arsenal.reserves[0]<starting,"held burst fire automatically reloads and repeats")
 gun.heat={"perShot":60,"recovery":10,"overheatRecovery":20};a.arsenal.reset();a.order_fire=false
 a.ammo[0]=0;a.arsenal.reserves[0]=5;a.arsenal.reload_weapon(0)
 check(a.arsenal.reloads[0]==0,"heat weapon never reloads")
 a.arsenal._emit(0,gun)
 check(a.arsenal.reserves[0]==4 and a.arsenal.heats[0]==60,"heat weapon directly consumes remaining ammunition")
 a.arsenal._emit(0,gun)
 check(a.arsenal.locked[0] and a.arsenal.heats[0]==100,"full heat locks weapon")
 a.arsenal.step_timers_script(2)
 check(a.arsenal.locked[0] and a.arsenal.heats[0]==60,"overheated weapon cools while locked")
 a.arsenal.step_timers_script(3)
 check(not a.arsenal.locked[0],"cooled weapon becomes usable")
 var button=screen.weapon_bar.get_child(0)
 a.arsenal.heats[0]=50;a.arsenal.locked[0]=false
 screen._update_weapon_button(button,0,"1")
 check(button.get_node("HeatFill").visible and is_equal_approx(button.get_node("HeatFill").anchor_right,0.5),"weapon card fills left half at 50 percent heat")
 check(button.get_node("Card/Ammo").text.begins_with("50% ("),"heat card shows percentage and remaining ammunition")
 a.arsenal.locked[0]=true;screen._update_weapon_button(button,0,"1")
 check(button.get_node("HeatFill").color.g<0.2,"overheated card uses red fill")
 a.boost_heat=0;a.boost_exhausted=false
 for i in range(60):screen._update_boost(1.0/60)
 check(screen.hud.get_node("Thruster").modulate.a==0,"full thruster fades away")
 screen.boost_display=5
 a.boost_heat=float(a.model.unit.get("boostCapacity",100));a.boost_exhausted=true;screen._update_boost(1.0/144)
 check(screen.hud.get_node("Thruster").value==0,"exhaustion shows zero fuel immediately without smoothing lag")
 check(screen.hud.get_node("Thruster").get_child(0).text=="OVERHEAT" and screen.hud.get_node("Thruster").modulate.a>0,"thruster overheat reappears with English warning")
 screen.queue_free();await process_frame;await process_frame
 print("WEAPON HEAT failures=",failures);quit(failures)
