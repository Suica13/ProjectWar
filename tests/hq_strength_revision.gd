extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func hit(w,id:String,amount:float,actor):
 var bonus:float=1+(float(actor.model.unit.get("attackBonuses",{}).get("shooting",0))+actor.abilities.attack_bonus("shooting"))/100.0
 bonus+=float(actor.model.unit.get("attackBonuses",{}).get("shell",0))/100.0
 w.city.damage_building(w.city.buildings[id].body,{"damageComponents":{"shell":amount*2/bonus}},actor)
func run():
 create_timer(20).timeout.connect(func():quit(2))
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=3;s.room.enemies=3
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 var allies=w.actors.filter(func(a):return a.team==0)
 var ids:Array=[]
 var total:=0.0
 for id in w.city.buildings:
  var b:Dictionary=w.city.buildings[id]
  if b.headquarters and b.owner==1:ids.append(id);total+=b.max_hp
 check(ids.size()==2 and is_equal_approx(total,150000.0*ids.size()),"HQ physical durability is independent of strength mapping")
 var id:String=ids[0];var hp:float=w.city.buildings[id].max_hp
 hit(w,id,hp*0.004,allies[0])
 check(w.stats_for(allies[0]).points==0,"sub-percent damage is retained without premature score")
 hit(w,id,hp*0.006,allies[0])
 check(w.stats_for(allies[0]).points==50,"cumulative one percent awards 50 points")
 check(w.gauge[1]==s.initial_strength()-floori(s.initial_strength()*0.25/ids.size()*0.01),"damage scales with half the HQ share")
 hit(w,id,hp*0.09,allies[0]);hit(w,id,hp*0.099,allies[1])
 check(w.stats_for(allies[0]).points==500 and w.stats_for(allies[1]).points==450,"damage score is tracked independently for each attacker")
 hit(w,id,hp*0.301,allies[2])
 check(w.gauge[1]==s.initial_strength()-floori(s.initial_strength()*0.25/ids.size()*0.5),"half HP costs one quarter of the HQ share")
 hit(w,id,hp*5,allies[2])
 check(w.economy.accounts[allies[0].actor_id].income==1500,"base damage and destruction both credit budget")
 check(w.stats_for(allies[0]).points==1500,"ten-percent participant gets 1000 destruction bonus")
 check(w.stats_for(allies[1]).points==450,"below ten percent receives no destruction bonus")
 check(w.stats_for(allies[2]).points==5000,"overkill is capped at actual remaining health")
 check(w.gauge[1]==s.initial_strength()-floori(s.initial_strength()*0.5/ids.size()),"destruction collects the remaining half")
 w._headquarters_destroyed(id,1,allies[2]);hit(w,id,hp,allies[2])
 check(w.stats_for(allies[2]).points==5000,"destroyed base cannot award duplicate points")
 var before:int=w.gauge[1]
 check(before==s.initial_strength()-floori(s.initial_strength()*0.5/ids.size()),"destruction cannot charge twice")
 hit(w,ids[1],hp,w.actors.filter(func(a):return a.team==1)[0])
 check(w.gauge[1]==before,"friendly HQ damage is ignored")
 var net=load("res://scripts/network/online_battle.gd").new();net.world=w;net.authority=true
 var snapshot:Dictionary=net.make_snapshot()
 check(snapshot.authority_state.hq_contributions==w.hq_contributions and snapshot.authority_state.hq_rewards_paid==w.hq_rewards_paid,"migration snapshot retains contribution and payout ledgers")
 net.free()
 for remaining in ids.slice(1):hit(w,remaining,hp*2,allies[0])
 check(w.gauge[1]==0 and w.ended,"all HQ destroyed exhausts strength and finishes battle")
 check(w.stats_for(allies[0]).points==1500+6000*(ids.size()-1),"final HQ bonus is recorded before final results")
 w.queue_free();await process_frame;await process_frame
 print("HQ STRENGTH failures=",failures);quit(failures)
