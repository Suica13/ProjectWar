extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var a=world.player;a.configure(session.default_config("RGM_79"));a.abilities.by_id.emergency_evasion={};a.abilities.runtime_mechanics=true
 for knocked in [false,true]:
  a.sim_time+=1.0;a.abilities.evasion=0 # Start each case after the previous roll guard expires.
  a.stun_remaining=2;a.health.knocked_down=knocked;a.dp=1000;a.visual.state_clip="Common_Dead";a.boost_exhausted=false;a.boost_heat=0
  a.abilities.boost_held=false;a.abilities.last_boost_tap=a.sim_time-0.1;a.order_boost=true;a.order_move=Vector2.RIGHT
  a.abilities.step(0.01)
  check(a.abilities.evasion>0 and a.stun_remaining==0 and a.dp==0 and not a.health.knocked_down and a.visual.state_clip.is_empty(),"evasion escapes stun and clears pose, knockdown="+str(knocked))
 a.model=a.model.duplicate(true)
 var gun:Dictionary=a.weapon_data(1).duplicate(true)
 for spec in [["beam_gun_single","beam","gun",40],["beam_rifle_single","beam","rifle",25],["sniper_single","beam","sniper",15],["sniper_single","shell","sniper",5]]:
  gun.template=spec[0];gun.type=spec[1];gun.category=spec[2];gun.heat=null
  a.model.weapons=[gun];a.model.main_slots=[0];a.model.secondary_slots=[];a.slot=0;a.secondary_slot=-1;a.arsenal.reset()
  if spec[1]=="beam":
   check(a.ammo[0]==0 and a.arsenal.reserves[0]==spec[3],"beam exact total reserve "+str(spec[3]))
   a.arsenal.reserves[0]=0;a.arsenal.resupply(2)
   check(a.arsenal.reserves[0]==int(spec[3]*2/5),"supply restores two reserve rounds")
  else:check(a.ammo[0]==5 and a.arsenal.reserves[0]==25,"shell sniper five rounds plus five reserve magazines")
 a.presentation_active=true;a.in_space=false;a.over_water=false;a.motor.tank=false;a.elevation=1;session.settings.particles=true
 var fx=world.propulsion_fx;fx.bursts.clear();fx.burst(a,"boostStart",4);fx.burst(a,"landing",4)
 check(fx.bursts.size()==2 and fx.bursts[0].count==fx.bursts[1].count and fx.bursts[0].count<36,"ignition uses landing spark count")
 a.elevation=10;fx.burst(a,"boostStart",4)
 check(fx.bursts.size()==2,"airborne boosting creates no ground sparks")
 world.queue_free();await process_frame;await process_frame
 print("EVASION SUPPLY failures=",failures);quit(failures)
