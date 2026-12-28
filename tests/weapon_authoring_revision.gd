extends SceneTree
const Rules=preload("res://scripts/core/developer_weapon_rules.gd")
var checks=0
var failures=0
func _initialize():call_deferred("run")
func check(ok,title):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func run():
 create_timer(90).timeout.connect(func():quit(99))
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 ui.page=1;ui.render();await process_frame
 check(ui.get_node("Margin/Layout/Body/Left/KitRow/Kit").visible,"kit selection stays available when editing weapons")
 var labels=[]
 collect_labels(ui.right,labels)
 check(not "直接命中伤害" in labels and not "子弹 · 直接命中伤害" in labels,"melee damage only appears in stages")
 check(labels.count("格斗伤害")==ui.session.weapon(ui.weapon_id).combos.size()+1,"exactly one damage editor per melee or counter stage")
 var buttons=[]
 collect_buttons(ui.middle,buttons)
 check(not buttons.any(func(b):return "设为" in b.text or b.text in ["玩家默认","AI 默认"]),"candidate cards have no preset buttons")
 check(buttons.any(func(b):return "主武器" in b.text and "EF_" in b.text) and ui.middle.has_node("KitCost/Value"),"weapon ID and kit cost")
 var cards=ui.middle.get_node("WeaponList/Cards")
 check(cards.get_child(-2).get_meta("action")=="shield" and cards.get_child(-1).get_meta("action")=="counter","shield and counter follow both five-slot groups")
 check(ui.right.find_child("Swap",true,false)!=null and ui.get_node("Margin/Layout/Body/Left/DefaultKit").visible,"swap and default kit available")
 var v=ui.session.variant()
 check(v.unit.abilities.any(func(a):return a.id=="tackle" and a.key=="E"),"tackle represented as E skill")
 check(v.weapons.all(func(w):return not "__Armory_" in str(w.get("clip",""))),"shared attack animation names normalized")
 var armed=root.get_node("Catalog").model({"unit":"RGM_79"})
 check(armed.weapons.all(func(w):return not "__Armory_" in str(w.get("clip",""))),"runtime weapons use shared animation names")
 ui.selected_action="counter";ui.render();buttons.clear();collect_buttons(ui.right,buttons)
 check(buttons.size()==2,"counter has exactly push and weapon F options")
 ui.selected_action="shield";ui.render();check(ui.right.get_child_count()>1,"shield inspector loads existing shield")
 var session=root.get_node("Session");session.reset_formation();session.create_room();session.room.team_size=2;session.room.enemies=3
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var shooter=world.player;shooter.model=shooter.model.duplicate(true);shooter.model.unit.attackBonuses={};shooter.abilities.active={}
 for i in range(world.actors.size()):
  var actor=world.actors[i];actor.position=Vector2(-10000+200*i,-10000);actor.awaiting_deployment=false;actor.hp=100000;actor.invulnerable=0;actor.shield_hp=0;actor.guarding=false;actor.facing=PI
  actor.model=actor.model.duplicate(true);actor.model.unit.defenses={};actor.team=0 if actor==shooter else 1
 world.spatial.rebuild(world.actors)
 var shot={"id":"TestPiercing","type":"shell","damageComponents":{"shell":1000.0},"damageProfile":{"direct":{"dp":0}},"tuning":{"speed":1000.0,"lifetime":2.0,"range":2000},"explicitLifetime":true,"projectile":{"spreadAngle":0},"penetrationCount":3,"penetrationFalloff":0.5,"hitEffect":""}
 var system=world.projectile_system;system.fire(shooter,shooter.position,Vector2.RIGHT,shot)
 for i in range(90):system.step(0.01)
 for index in range(1,4):check(is_equal_approx(100000-world.actors[index].hp,1000*pow(0.5,index-1)),"actual penetration damage on target "+str(index))
 check(system.active.is_empty(),"projectile terminates after configured hit count")
 shot.penetrationCount=1;shot.projectile.noCollision=true;shot.projectile.explodeAtTarget=true;shooter.order_target=shooter.position+Vector2(350,0)
 var previous=world.actors[1].hp;system.fire(shooter,shooter.position,Vector2.RIGHT,shot)
 for i in range(40):system.step(0.01)
 check(world.actors[1].hp==previous and system.active.is_empty(),"no-collision shot passes enemy and ends at cursor target")
 check(is_equal_approx(Rules.falloff({"explosionEdgeMultiplier":0.2},100,0,100),0.2),"explosion outer edge multiplier")
 check(is_equal_approx(Rules.falloff({"explosionEdgeMultiplier":0.2},50,0,100),0.6),"explosion falloff interpolates continuously")
 # Capacities are cached at loadout initialization. Apply the authored
 # override before building the firing plans, on a weapon that uses ammo.
 var gun_index=int(shooter.model.main_slots[1])
 shooter.model.weapons[gun_index].reserveAmmo=17
 shooter.arsenal.reset()
 check(shooter.arsenal.reserve_capacity(gun_index)==17 and shooter.arsenal.reserves[gun_index]==17,"explicit reserve ammo overrides legacy limits")
 var melee_index=int(shooter.model.main_slots[0]);var w=shooter.arsenal.weapon(melee_index)
 var stage=w.combos[0].duplicate(true);stage.damageComponents={"melee":4321.0,"meleeAP":100.0};stage.dpDamage=123;w.combos[0]=stage
 shooter.arsenal._begin_melee(melee_index,0)
 check(shooter.arsenal.melee_payload.damageComponents==stage.damageComponents,"melee stage damage reaches hit payload")
 shooter.model.unit.counterMode="push";shooter.arsenal.begin_special(melee_index,w.clashFinish,world.actors[1],1,1)
 check(shooter.arsenal.special_stage.clip=="Common_Push_A","counter mode uses push animation")
 shooter.model.unit.counterMode="weapon_f";shooter.arsenal.begin_special(melee_index,w.clashFinish,world.actors[1],1,1)
 check(shooter.arsenal.special_stage.clip==Rules.canonical(str(w.clashFinish.clip)),"counter mode uses corresponding weapon F")
 var tank=root.get_node("Catalog").model({"unit":"Type61"})
 check(not tank.unit.abilities.any(func(a):return a.id=="tackle"),"Type 61 tank has no tackle skill")
 world.queue_free();ui.queue_free();await process_frame;await process_frame
 print("WEAPON AUTHORING CHECKS ",checks," FAILURES ",failures);quit(failures)
func collect_buttons(node,output):
 for child in node.get_children():
  if child is Button:output.append(child)
  collect_buttons(child,output)

func collect_labels(node,output):
 for child in node.get_children():
  if child is Label:output.append(child.text)
  collect_labels(child,output)
