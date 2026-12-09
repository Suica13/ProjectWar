extends SceneTree
var failures:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func run():
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=2;s.room.enemies=2
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 check(w.gauge==[10000,10000],"strength uses largest team times 5000")
 var friendly=s.city.bases.filter(func(b):return int(b.owner)==0)[0]
 var enemies=s.city.bases.filter(func(b):return int(b.owner)==1)
 var own:Dictionary=w.city.buildings["hq-"+str(friendly.id)]
 var share:float=s.initial_strength()*0.5/enemies.size()
 check(is_equal_approx(own.hp,100000),"HQ retains physical durability independent of half strength share")
 var weapon={"damageComponents":{"shell":9999999},"type":"shell"}
 w.city.damage_building(own.body,weapon,w.player)
 check(is_equal_approx(own.hp,100000),"friendly headquarters immune")
 var first:Dictionary=w.city.buildings["hq-"+str(enemies[0].id)]
 w.city.damage_building(first.body,weapon,w.player)
 check(first.hp==0 and w.gauge[1]==10000-floori(share),"headquarters damage deducts its half-pool share once")
 w.city.damage_building(first.body,weapon,w.player)
 check(w.gauge[1]==10000-floori(share),"repeat destruction cannot double score")
 check(not w.deployment_choices(1).any(func(b):return b.id==enemies[0].id),"destroyed headquarters excluded from deployment")
 var visitor=w.actors[2];visitor.position=Vector2(enemies[0].x,enemies[0].y);visitor.hp=1000;visitor.invulnerable=0;visitor.velocity=Vector2.ZERO
 w._step_objectives(5)
 check(visitor.hp==1000 and not visitor.supplying,"destroyed headquarters cannot supply")
 for i in range(1,enemies.size()):w.city.damage_building(w.city.buildings["hq-"+str(enemies[i].id)].body,weapon,w.player)
 check(w.ended and w.gauge[1]==0 and s.last_result.winner==0,"all headquarters destroyed ends match")
 var a=w.actors[0];var b=w.actors[1]
 a.position=Vector2(1000,1000);b.position=Vector2(1050,1000);a.is_player=true;b.is_player=true;a.stun_remaining=0;b.stun_remaining=0
 var record={"a":a,"b":b,"elapsed":2.99,"progress":0.0,"spark":0.0}
 for actor in [a,b]:actor.clash={"record":record,"slot":0,"side":1 if actor==a else -1,"accepted":0,"used":0,"held":false,"position":actor.position,"facing":actor.facing};actor.order_fire=false
 w.melee_system.clashes=[record];w.melee_system.step(0.02)
 check(a.clash.is_empty() and b.clash.is_empty() and a.knockback.x<0 and b.knockback.x>0,"three-second clash separates both combatants")
 w.queue_free();await process_frame;await process_frame
 print("BASE RULES failures=",failures);quit(failures)
