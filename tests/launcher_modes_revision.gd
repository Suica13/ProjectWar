extends SceneTree
const L=preload("res://scripts/core/launcher_rules.gd")
var checks=0
var failures=0
func check(ok,title):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func _initialize():call_deferred("run")
func run():
 create_timer(90).timeout.connect(func():quit(99))
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 var gatling="ZN_MS_07B3_Minigun"
 ui.clear(ui.right)
 load("res://scripts/developer/weapon_fields.gd").build(ui,gatling)
 var found=false
 for spin in ui.right.find_children("*","SpinBox",true,false):
  if spin.step==0.001 and is_equal_approx(spin.value,0.075):
   found=true
   check(is_equal_approx(spin.custom_arrow_step,0.01),"interval arrow steps by a hundredth")
   spin.value=0.085
   check(is_equal_approx(ui.session.weapon(gatling).tuning.interval,0.085),"three decimal interval edits reach weapon data")
 check(found,"Gatling editor retains 0.075")
 var id=""
 for key in ui.session.weapon_templates:
  var source=ui.session.weapon(key)
  if source.get("category","")=="machine_gun":id=key;break
 for kind in ["normal","sniper","guided","mortar"]:
  ui.session.change_weapon(id,["weaponClass"],kind);ui.clear(ui.right)
  load("res://scripts/developer/weapon_fields.gd").build(ui,id)
  var labels=[];collect(ui.right,labels)
  check(labels.has("狙击视野偏移倍率")==(kind=="sniper"),kind+" scope visibility")
  check(labels.has("完整锁定时间 / 秒（越小越快）")==(kind=="guided"),kind+" lock visibility")
  check(labels.has("选点范围")==(kind=="mortar"),kind+" mortar visibility")
 check(L.normalize({"weaponClass":"normal","mortar":{},"category":"sniper","template":"sniper_x","lockSeconds":2}).get("lockSeconds")==0,"ordinary removes legacy specialized behavior")
 check(L.normalize({"weaponClass":"mortar"}).mortar.has("channel"),"new mortar has complete runtime defaults")
 check(L.normalize({"fireMode":"auto","chargeSeconds":2,"burst":{"count":3}}).chargeSeconds==2,"imported charge settings preserved")
 check(L.mode({"fireMode":"semi","parameters":{"kind":"head_vulcan"}})=="salvo","legacy head vulcan classified as salvo")
 var missile_id="EF_GroundTypeMissileLauncher"
 var salvo=ui.session.weapon(missile_id)
 check(L.mode(salvo)=="salvo" and not L.repeats(salvo) and salvo.volley.count==3,"legacy three-round launcher is a single salvo")
 ui.clear(ui.right)
 load("res://scripts/developer/weapon_fields.gd").build(ui,missile_id)
 var volley_labels=[]
 collect(ui.right,volley_labels)
 check(volley_labels.has("每轮发数") and volley_labels.has("轮内间隔 / 秒"),"editor exposes the real volley")
 ui.session.change_weapon(missile_id,["fireModeConfigured"],true)
 for mode in ["semi","auto"]:
  ui.session.change_weapon(missile_id,["fireMode"],mode)
  var single=ui.session.weapon(missile_id)
  check(L.mode(single)==mode and not single.has("burst") and not single.has("volley") and not single.has("fireCycle"),"editor "+mode+" clears old volley")
 ui.session.change_weapon(missile_id,["fireMode"],"burst")
 ui.session.change_weapon(missile_id,["volley"],{"count":2,"interval":0.15,"schedule":[]})
 var edited=ui.session.weapon(missile_id)
 check(edited.volley.schedule.is_empty() and edited.volley.count==2 and L.repeats(edited),"new burst doesn't inherit old schedule")
 ui.session.weapon_changes.erase(missile_id)
 var session=root.get_node("Session");session.reset_formation();session.create_room()
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var actor=world.player;var index=int(actor.model.main_slots[1]);actor.slot=index;actor.secondary_slot=-1
 actor.model=actor.model.duplicate(true)
 var w=actor.model.weapons[index];w.clear();w.merge({"id":"test_salvo","fireMode":"salvo","type":"shell","tuning":{"interval":0.5,"speed":1000,"lifetime":1,"range":1000,"reload":1},"projectile":{},"burst":{"count":3,"interval":0.1},"damage":0})
 actor.arsenal.reset()
 actor.hp=10000;actor.stun_remaining=0;actor.guarding=false;actor.ammo[index]=100;actor.arsenal.jobs.clear()
 var events=[];actor.fired.connect(func(_a,_o,_d,_w):events.append(1))
 actor.order_fire=true;actor.arsenal.step(0.01)
 actor.order_fire=false
 for i in range(50):actor.arsenal.step(0.01)
 check(events.size()==3,"release completes entire salvo")
 actor.order_fire=true
 for i in range(200):actor.arsenal.step(0.01)
 check(events.size()==6,"holding salvo does not automatically repeat")
 actor.order_fire=false;actor.arsenal.step(0.01);w.fireMode="burst";actor.arsenal.reset();actor.order_fire=true
 for i in range(150):actor.arsenal.step(0.01)
 check(events.size()>9,"held burst repeats after recovery")
 check(not L.repeats({"fireMode":"salvo"},true) and L.repeats({"fireMode":"burst"},true),"secondary obeys same salvo and burst rules")
 for suit in ["MS_07B3","MS_07H8"]:
  actor.configure(session.default_config(suit))
  actor.set_deployment_pending(false)
  actor.entry_remaining=0
  actor.slot=actor.weapon_ids.find(gatling)
  check(actor.slot>=0 and is_equal_approx(actor.weapon_data().tuning.interval,0.075),suit+" Gatling interval")
  for hz in [60,120]:
   events.clear()
   actor.arsenal.reset()
   actor.order_fire=true
   for tick in range(hz*3):actor.arsenal.step(1.0/hz)
   check(events.size()==40,suit+" 3s at "+str(hz)+" Hz emits 40 shots, got "+str(events.size()))
  actor.model=actor.model.duplicate(true)
  actor.model.weapons[actor.slot].tuning.interval=0.01
  actor.arsenal.reset()
  events.clear()
  for tick in range(13):actor.arsenal.step(1.0/60)
  check(events.size()==19,suit+" 0.01s automatic interval preserves sub-tick fire rate, got "+str(events.size()))
 var origins=[]
 actor.fired.connect(func(_a,o,_d,shot):
  if shot.id=="EF_RX_79_BD_ChestMG":origins.append(o))
 for suit in ["RX_79_BD_1","RX_79_BD_2","RX_79_BD_2_NMBS","RX_79_BD_3"]:
  for variant in root.get_node("Catalog").definition(suit).data.variants:
   actor.configure(session.default_config(suit,variant.id))
   actor.set_deployment_pending(false)
   actor.entry_remaining=0
   actor.slot=actor.weapon_ids.find("EF_RX_79_BD_ChestMG")
   actor.order_fire=false
   actor.arsenal.reset()
   actor.visual.update_pose(0.01)
   var label=suit+"/"+variant.id
   var plan=actor.arsenal.plans[actor.slot]
   check(L.mode(actor.weapon_data())=="auto" and plan.primary_repeat and plan.offsets.size()==1,label+" automatic chest gun")
   origins.clear()
   actor.order_fire=true
   actor.arsenal.step(0.01)
   actor.order_fire=false
   for tick in 50:actor.arsenal.step(0.01)
   check(origins.size()==1,label+" tap only fires once")
   actor.order_fire=true
   for tick in 51:actor.arsenal.step(0.01)
   var fired=origins.size()
   check(fired==5 and origins[0]!=origins[1] and origins[0].is_equal_approx(origins[2]),label+" held trigger alternates mounts, count="+str(fired))
   actor.order_fire=false
   for tick in 50:actor.arsenal.step(0.01)
   check(origins.size()==fired,label+" release stops immediately")
 world.queue_free();ui.queue_free();await process_frame
 print("LAUNCHER CHECKS ",checks," FAILURES ",failures);quit(failures)
func collect(node,out):
 for child in node.get_children():
  if child is Label:out.append(child.text)
  collect(child,out)
