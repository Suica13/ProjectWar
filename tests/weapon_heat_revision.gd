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
 a.arsenal.step_timers(1)
 check(a.arsenal.heats[0]==45 and gun.heat.recovery==10,"normal cooling is 1.5x and keeps the authored base rate")
 a.arsenal._emit(0,gun)
 check(a.arsenal.locked[0] and a.arsenal.heats[0]==100,"full heat locks weapon")
 a.arsenal.step_timers(2)
 check(a.arsenal.locked[0] and a.arsenal.heats[0]==40,"overheated weapon cools 1.5x while locked")
 a.arsenal.step_timers(1.34)
 check(not a.arsenal.locked[0],"cooled weapon becomes usable")
 var button=screen.weapon_bar.get_child(0)
 a.arsenal.heats[0]=35;a.arsenal.locked[0]=false
 screen._update_instruments(0.01)
 check(is_equal_approx(button.fill,0.65) and not button.recovering,"beam icon tracks heat headroom before lock")
 check(button.ammo_label.text=="%d/%d"%[a.arsenal.reserves[0],a.arsenal.reserve_capacity(0)],"beam number tracks actual ammo")
 a.arsenal.heats[0]=100;a.arsenal.locked[0]=true;screen._update_instruments(0.01)
 check(button.recovering and button.fill==0.0,"overheat starts with fully red icon")
 a.arsenal.step_timers(5.0/3.0);screen._update_instruments(0.01)
 check(button.recovering and is_equal_approx(button.fill,0.5),"overheated weapon fills from the left while cooling")
 a.arsenal.step_timers(5.0/3.0);screen._update_instruments(0.01)
 check(not button.recovering and button.fill==1.0 and button.flash_left>0,"overheat completion flashes once")
 a.arsenal.reserves[0]=0;screen._update_instruments(0.01)
 check(button.fill==0.0 and button.flash_left==0,"a depleted beam weapon stays empty")
 a.dp=0;a.boost_heat=0;a.boost_exhausted=false
 screen._update_instruments(0.01)
 check(screen.ring_remaining==Vector2.ONE,"full DP and fuel arcs")
 a.dp=float(a.model.unit.get("duel",{}).get("dpMax",1000))*0.25
 a.boost_heat=a.motor.boost_capacity*0.6
 screen._update_instruments(0.01)
 var levels:Vector2=screen.player_marker.material.get_shader_parameter("remaining")
 check(is_equal_approx(screen.hud.get_node("Vitals/Thruster").value,levels.y),"blue bar tracks remaining fuel")
 check(levels.is_equal_approx(Vector2(0.75,0.4)),"DP and boost are independent and normalized")
 a.dp=1e6;a.boost_heat=a.motor.boost_capacity;a.boost_exhausted=true
 screen._update_instruments(0.01)
 check(screen.ring_remaining==Vector2.ZERO and screen.ring_material.get_shader_parameter("overheated"),"empty gauges and overheat reach the shader immediately")
 check(screen.hud.get_node("Vitals/Thruster").value==0,"blue bar empties with the arc")
 check(screen.secondary_card.visible and screen.secondary_card.disabled and screen.secondary_card.get_node("Empty").visible,"empty secondary keeps its panel")
 a.dp=0;a.boost_heat=0;a.boost_exhausted=false
 screen._update_instruments(0.01)
 check(screen.hud.get_node("Vitals/Thruster").value==1 and screen.ring_remaining==Vector2.ONE and not screen.ring_material.get_shader_parameter("overheated"),"full gauges restored after overheat")
 screen.queue_free();await process_frame;await process_frame
 print("WEAPON HEAT failures=",failures);quit(failures)
