extends SceneTree
var Combat
const Resources=preload("res://scripts/core/unit_resources.gd")
var failures:=0
var fired:=0
func _initialize():call_deferred("run")
func check(ok:bool,label:String):
 print("PASS: " if ok else "FAIL: ",label)
 if not ok:failures+=1
func equip(a,weapons:Array,main:Array,secondary:Array=[]):
 a.model=a.model.duplicate(true);a.model.weapons=weapons;a.model.main_slots=main;a.model.secondary_slots=secondary
 a.slot=int(main[0]);a.secondary_slot=int(secondary[0]) if not secondary.is_empty() else -1
 a.weapon_ids=weapons.map(func(w):return w.id);a.arsenal.reset();a.visual.model=a.model;a.visual.weapon_slot=a.slot
 a.order_fire=false;a.fire_held=false;a.order_secondary=false;a.guarding=false;a.stun_remaining=0;a.abilities.active={}
func weapon(id:String)->Dictionary:return Resources.resolve({"$resource":"res://data/library/weapons/"+id+"/weapon.json"}).duplicate(true)
func run():
 Combat=load("res://scripts/ai/combat.gd")
 create_timer(40).timeout.connect(func():quit(2))
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=1;s.room.enemies=1
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false);w.ai_enabled=false
 var a=w.player;var b=w.actors[1]
 for actor in [a,b]:actor.awaiting_deployment=false;actor.entry_remaining=0;actor.collision_layer=0;actor.collision_mask=0;actor.invulnerable=0
 for building in w.city.buildings.values():building.body.collision_layer=0
 await physics_frame
 a.is_player=false;a.position=Vector2(1000,1000);b.position=Vector2(3000,1000);a.facing=0;b.velocity=Vector2.ZERO
 w.spatial.rebuild(w.actors);w.elapsed=10
 var mortar:=weapon("Common_Mortar")
 equip(a,[mortar],[0])
 var state:Dictionary={"fire_after":0}
 var plan:Dictionary=Combat.plan(w.ai,a,state,b,b.position,false,1)
 check(plan.artillery_slot==0 and plan.move==Vector2.ZERO and not plan.fire,"mortar selects a real artillery request and stops movement")
 check(w.ai.in_sight(a,b),"artillery acquires targets beyond ordinary sight")
 var base_plan:Dictionary={"slot":a.slot,"fire":false,"move":Vector2.RIGHT,"clear":false,"scoped":false,"artillery_slot":-1}
 w.ai.StructureCombat.apply(w.ai,a,base_plan,b.position)
 check(base_plan.artillery_slot==0 and base_plan.move==Vector2.ZERO,"artillery can bombard HQ objectives through the same weapon channel")
 a.fired.connect(func(_a,_p,_d,_w):fired+=1)
 w.ai.think(a);w.ai.memory[a.actor_id].fire_after=0;w.ai.memory[a.actor_id].next_decision=0;w.ai.think(a)
 check(w.commands[a.actor_id].has("artillery_slot"),"modular AI forwards artillery intent to the world")
 w._apply_command(a,w.commands[a.actor_id]);w.commands.clear()
 for i in range(460):a.arsenal.step(1.0/60)
 check(fired==3,"real mortar schedule emits all three shells")
 equip(a,[mortar],[0]);b.position=a.position+Vector2(100,0);w.spatial.rebuild(w.actors)
 plan=Combat.plan(w.ai,a,state,b,b.position,false,1)
 check(plan.artillery_slot<0,"artillery refuses point-blank self-blast")
 b.position=Vector2(3000,1000);b.elevation=50;w.spatial.rebuild(w.actors)
 check(Combat.plan(w.ai,a,state,b,b.position,false,1).artillery_slot<0,"ground barrage does not target elevated aircraft")
 b.elevation=1
 var friend=load("res://scripts/combat_actor.gd").new();friend.config=s.default_config("RGM_79");friend.team=a.team;friend.actor_id=2;w.add_child(friend);w.actors.append(friend);friend.awaiting_deployment=false;friend.position=b.position
 w.spatial.rebuild(w.actors)
 check(not Combat.artillery_safe(w.ai,a,mortar,b.position),"friendly units block unsafe barrage points")
 friend.position=Vector2(7000,5000);w.spatial.rebuild(w.actors)
 var rifle:=weapon("EF_LongRangeBeamSniperRifle")
 equip(a,[rifle],[0]);b.position=a.position+Vector2(1200,0);w.spatial.rebuild(w.actors)
 plan=Combat.plan(w.ai,a,state,b,b.position,false,1)
 check(plan.scoped and plan.move==Vector2.ZERO and plan.fire,"sniper holds range and scopes before taking an aligned shot")
 b.position=a.position+Vector2(200,0);plan=Combat.plan(w.ai,a,state,b,b.position,false,1)
 check(not plan.scoped and plan.move.x<0,"sniper retreats and leaves scope when rushed")
 a.broken_parts["rightArm"]=true
 check(not Combat.ready(a,0),"broken weapon arm excludes unusable weapon")
 check(w.ai.inventory(a)[0]==0,"broken mount never supplies an AI readiness or stock bit")
 var fallback:=rifle.duplicate(true);fallback.id="head_probe";fallback.requiredParts=[]
 equip(a,[rifle,fallback],[0,1]);state.weapon_until=0
 check(Combat.select(w.ai,a,state,b,200,1)==1,"broken primary yields to an operable alternative")
 equip(a,[weapon("EF_BeamSaber_A")],[0]);b.position=a.position+Vector2(80,0)
 check(not Combat.plan(w.ai,a,state,b,b.position,false,0).fire,"melee plan cannot bypass broken-arm readiness")
 a.broken_parts.clear()
 var charge:=rifle.duplicate(true);charge.id="charge_probe";charge.chargeSeconds=0.4
 equip(a,[rifle,charge],[0],[1]);b.position=a.position+Vector2(1000,0)
 plan=Combat.plan(w.ai,a,state,b,b.position,false,1)
 check(plan.secondary,"secondary charge starts independently")
 var inventory:PackedByteArray=w.ai.inventory(a)
 for i in a.arsenal.simulated_slots:
  check(Combat.ready(a,i,inventory)==Combat.ready(a,i),"one decision sees current readiness %d"%i)
  check(bool(inventory[i]&Combat.STOCK)==a.arsenal.native_kernel.in_stock(i),"one decision sees reserve stock %d"%i)
 var clocks:Array=a.arsenal.reloads
 clocks[1]=2.0
 var edited:PackedByteArray=w.ai.inventory(a)
 check(not Combat.ready(a,1,edited) and Combat.ready(a,1,inventory),"retained reload edits affect only the next read")
 clocks[1]=0.0
 a.arsenal.secondary_charge=0.5
 check(not Combat.plan(w.ai,a,state,b,b.position,false,1).secondary,"secondary releases at full charge")
 var turret:=rifle.duplicate(true);turret.muzzle={"bone":"Turret"};a.facing=PI/2;a.turret_angles={"Turret":-PI/2}
 check(Combat.aligned(a,turret,Vector2.RIGHT,0.99),"vehicle cannon aims using turret bearing rather than hull alone")
 var bomb:=weapon("Common_Bomb_FF_B2")
 equip(a,[bomb],[0]);a.elevation=80;a.facing=0;a.velocity=Vector2(300,0)
 var flight:float=sqrt(2*(a.elevation-3)/float(bomb.airBomb.gravity))
 b.position=a.visual.muzzle_position(0)+a.velocity*flight;b.velocity=Vector2.ZERO;w.spatial.rebuild(w.actors)
 plan=Combat.plan(w.ai,a,state,b,b.position,false,1)
 check(plan.fire and plan.move.length()>0.9,"aircraft releases bomb when ballistic landing overlaps target and keeps flying")
 equip(a,[rifle,bomb],[0,1]);state.weapon_until=w.elapsed+10
 check(Combat.select(w.ai,a,state,b,a.position.distance_to(b.position),1)==1,"mixed aircraft loadout selects bomb in ballistic release window")
 equip(a,[bomb],[0])
 b.position+=Vector2(0,400);w.spatial.rebuild(w.actors)
 check(not Combat.plan(w.ai,a,state,b,b.position,false,1).fire,"aircraft does not drop bombs merely because target is within gun range")
 a.elevation=1;a.velocity=Vector2.ZERO
 var counter:=weapon("MeleeCounter_dual_Lv1")
 equip(a,[counter],[0]);b.position=a.position+Vector2(80,0);b.arsenal.combo=0
 plan=Combat.plan(w.ai,a,state,b,b.position,false,1)
 check(plan.fire and not plan.guard,"counter weapon is not suppressed by generic guard command")
 b.arsenal.combo=-1
 check(w.ai.issue_order(a.actor_id,"commander",{"kind":"hold","position":a.position,"priority":10,"ttl":5}),"authority accepts commander intent")
 check(w.ai.issue_order(a.actor_id,"map_script",{"kind":"move","position":Vector2(2000,2000),"priority":20,"ttl":1}),"map script can override by explicit priority")
 check(w.ai.orders.active(a.actor_id,w.elapsed).kind=="move","higher priority wins")
 check(w.ai.orders.active(a.actor_id,w.elapsed+2).kind=="hold","expiry resumes lower priority producer")
 var snapshot:Dictionary=w.ai.orders.snapshot();var restored=load("res://scripts/battle_cs/WarAiOrders.cs").new();restored.restore(snapshot)
 check(restored.active(a.actor_id,w.elapsed+2).kind=="hold","authority migration retains intent and expiry")
 w.is_authority=false
 check(not w.ai.issue_order(a.actor_id,"commander",{"kind":"move"}),"non-authority cannot inject orders")
 w.is_authority=true
 check(not w.ai.orders.issue(a.actor_id,"bad",{"kind":"patrol","waypoints":[Vector2.INF]},w.elapsed),"invalid waypoint is rejected")
 check(not w.ai.orders.issue(a.actor_id,"bad",{"kind":"patrol","waypoints":"invalid"},w.elapsed),"non-array patrol data is rejected")
 var bounded=load("res://scripts/battle_cs/WarAiOrders.cs").new()
 for producer in range(4):bounded.issue(a.actor_id,"producer"+str(producer),{"kind":"hold","ttl":1},0)
 check(not bounded.issue(a.actor_id,"fifth",{"kind":"hold"},0),"simultaneous command producers remain bounded")
 check(bounded.issue(a.actor_id,"fresh",{"kind":"hold"},2),"expired command producers release their slots before the next think")
 var excess:Array=[];excess.resize(33);excess.fill(Vector2.ZERO)
 check(not bounded.issue(a.actor_id,"large",{"kind":"move","waypoints":excess},2),"unused waypoint payloads cannot bypass the order size limit")
 w.ai.clear_order(a.actor_id)
 check(w.ai.issue_order(a.actor_id,"map_script",{"kind":"patrol","waypoints":[a.position,Vector2(1800,1000)]}),"generic patrol accepts reusable route")
 var objective:Dictionary=w.ai.orders.objective(a,{}, {"position":Vector2.ZERO,"hq":false},w.elapsed)
 check(objective.position==Vector2(1800,1000),"patrol advances after reaching waypoint")
 w.ai.clear_order(a.actor_id)
 check(w.ai.issue_order(a.actor_id,"commander",{"kind":"attack","target":b.actor_id}),"attack intent accepts an actor target")
 objective=w.ai.orders.objective(a,{}, {"position":Vector2(900,900),"hq":true},w.elapsed)
 check(objective.position==b.position,"attack destination follows the commanded target")
 b.awaiting_deployment=true
 objective=w.ai.orders.objective(a,{}, {"position":Vector2(900,900),"hq":true},w.elapsed)
 check(objective.position==Vector2(900,900),"unavailable attack target falls back instead of routing to map origin")
 b.awaiting_deployment=false
 var net=load("res://scripts/network/online_battle.gd").new();net.world=w;net.authority=true
 var recovery:Dictionary=net.make_snapshot()
 check(recovery.authority_state.ai_orders.entries.has(a.actor_id),"network recovery includes generic orders")
 var codec=load("res://scripts/network/battle_codec.gd")
 w.ai.clear_order(a.actor_id)
 net._restore_simulation(codec.unpack(codec.pack(recovery)))
 var recovered:Dictionary=w.ai.orders.active(a.actor_id,w.elapsed)
 check(recovered.get("kind")=="attack" and recovered.get("target")==b.actor_id,"compressed authority recovery restores executable AI intent")
 w.ai.memory[a.actor_id]={"next_decision":999.0,"rethink":999.0}
 w.ai.clear_order(a.actor_id)
 check(w.ai.memory[a.actor_id].next_decision==0 and w.ai.orders.active(a.actor_id,w.elapsed).is_empty(),"clearing commander intent schedules an immediate ordinary decision")
 net.free()
 w.queue_free();await process_frame;await process_frame
 print("MODULAR AI failures=",failures);quit(failures)
