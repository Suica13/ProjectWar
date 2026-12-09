extends SceneTree
const B=preload("res://scripts/developer/projectile_catalog.gd")
var failures=0
var checks=0
func check(ok,title):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func _initialize():call_deferred("run")
func run():
 create_timer(90).timeout.connect(func():quit(99))
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 var id=""
 for key in ui.session.weapon_templates:
  if ui.session.weapon(key).get("category","")=="machine_gun":id=key;break
 for kind in ["machine","machine_he","beam_rifle","beam_rifle_he","beam_gun","beam_gun_he"]:
  ui.session.change_weapon(id,["bulletKind"],kind);ui.clear(ui.right)
  load("res://scripts/developer/weapon_fields.gd").build(ui,id)
  var labels=[];collect(ui.right,labels)
  check(labels.has("爆炸参数")==kind.ends_with("_he"),kind+" explosion controls")
  check(labels.has("发射器") and labels.has("子弹"),"separate frames for "+kind)
  check(labels.has("换弹动作") and labels.has("换弹音效") and labels.has("换弹完成音效"),"reload animation and sounds for "+kind)
  check(labels.has("开火特效") and labels.has("开火声音") and labels.has("命中特效") and labels.has("命中音效"),"presentation fields for "+kind)
 for key in ui.session.weapon_templates:
  var melee=ui.session.weapon(key)
  if melee.get("combos",[]).is_empty():continue
  ui.clear(ui.right);load("res://scripts/developer/weapon_fields.gd").build(ui,key)
  var labels=[];collect(ui.right,labels)
  check(labels.has("命中音效"),"melee exposes impact sound");break
 var gallery=load("res://scripts/developer/asset_gallery.gd").new();root.add_child(gallery)
 gallery.setup(ui.session,func(_path):pass,2)
 check(gallery.category.disabled and gallery.filtered.all(func(path):return 2 in gallery.items[path].groups),"weapon gallery restricted to weapon icons")
 gallery.queue_free()
 var session=root.get_node("Session");session.reset_formation();session.create_room()
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var effects=[];world.visual_effect.connect(func(id,_p,_a,_attachment):effects.append(id))
 world.weapon_impact({"hitEffect":"TestHit","explosionEffect":"TestExplosion","explosionRadius":100,"hitSound":"","explosionSound":""},Vector2.ZERO,0,true)
 check(effects==["TestHit","TestExplosion"],"impact and explosion use separate effects")
 effects.clear();world.weapon_impact({"hitEffect":"TestHit","explosionEffect":"TestExplosion","explosionRadius":0},Vector2.ZERO,0,true)
 check(effects==["TestHit"],"non-explosive round never triggers explosion effect")
 var actor=world.player;var w=actor.arsenal.weapon(actor.slot);w.chargeEffect="TestCharge";w.chargeReadyEffect="TestReady"
 var other=int(actor.model.main_slots[1]);var other_weapon=actor.arsenal.weapon(other)
 other_weapon.reloadSound="test_reload";other_weapon.reloadEndSound="test_end"
 check(world.weapon_event_sound(actor,"reloadStart",{"slot":other})=="test_reload","reload uses event weapon instead of held weapon")
 check(world.weapon_event_sound(actor,"reloadEnd",{"slot":other})=="test_end","reload completion uses configured sound")
 other_weapon.reloadSound=""
 check(world.weapon_event_sound(actor,"reloadStart",{"slot":other})=="","explicit silent reload overrides default")
 effects.clear();world._feedback(actor,"chargeStart",{"slot":actor.slot});world._feedback(actor,"chargeReady",{"slot":actor.slot})
 check(effects==["TestCharge","TestReady"],"charge events use weapon effects")
 world.queue_free();ui.queue_free();await process_frame
 print("PRESENTATION CHECKS ",checks," FAILURES ",failures);quit(failures)
func collect(node,out):
 for child in node.get_children():
  if child is Label:out.append(child.text)
  collect(child,out)
