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
 check_visual_editor(ui,world)
 world.queue_free();ui.queue_free();await process_frame
 print("PRESENTATION CHECKS ",checks," FAILURES ",failures);quit(failures)
func pick(ui,name,text):
 var node=ui.right.find_child(name,true,false)
 if node!=null:
  for i in node.item_count:
   if node.get_item_text(i)==text:
    node.select(i);node.item_selected.emit(i);return
 check(false,"missing "+name+" option "+text)
func check_visual_editor(ui,world):
 var beam=load("res://scripts/components/beam_batch.gd")
 ui.session.load_unit("MS_09R")
 ui.session.kit_index=ui.session.documents.MS_09R.variants.find_custom(func(v):return v.id=="kit_0")
 ui.page=1;ui.select_weapon_card("default_main",1)
 var key="ZN_BeamBazooka"
 var before=ui.session.weapon(key)
 check(ui.weapon_id==key and ui.right.find_child("HeavyBeamColor",true,false)!=null,"Rick Dom loads the heavy profile")
 pick(ui,"FlashStyle","重型光束迸发")
 pick(ui,"ImpactStyle","步枪冲击")
 pick(ui,"ShotStyle","光束枪")
 pick(ui,"BeamColor","绿色")
 var w=ui.session.weapon(key)
 check(w.get("visualFx",{})=={"fire":"beam_rocket","impact":"beam_rifle","shot":"beam_gun"},"independent profiles survive editor rebuild")
 check(w.tuning==before.tuning and w.damageComponents==before.damageComponents and w.projectile==before.projectile,"visual edits preserve gameplay and shared bullet")
 var saved=JSON.parse_string(JSON.stringify(ui.session.weapon_changes[key]))
 var shot_weapon=ui.session.Store.merge(before,saved)
 var ps=world.projectile_system
 var origin=world.camera.position
 var old_count=world.effects.size()
 ps.fire(world.player,origin,Vector2.RIGHT,shot_weapon)
 var p=ps.active.back()
 check(not p.bolt_heavy and not p.bolt_rifle and p.bolt_tint.is_equal_approx(beam.COLORS.Green),"serialized selection produces a green short pulse")
 check(world.effects.size()==old_count+1 and world.effects.back().attachment.get("heavy",false),"single heavy flash for short pulse")
 p.position+=Vector2(150,0)
 ps.play_impact(p,p.weapon,world.actors[1])
 check(world.effects.back().attachment.get("rifle_impact",false),"rifle impact independent of shot length")
 pick(ui,"ShotStyle","火箭筒")
 pick(ui,"FlashStyle","小口径")
 pick(ui,"ImpactStyle","加农炮")
 var rocket=ui.session.weapon(key)
 ps.fire(world.player,origin,Vector2.RIGHT,rocket)
 p=ps.active.back()
 check(p.bolt_tint.a==0 and p.exhaust_offset>0 and p.weapon.projectile.texture.ends_with("Bazooka_1.png"),"shell preset uses rocket motor and body")
 check(world.effects.back().attachment.get("small_muzzle",false),"shell flash profile selected")
 ps.play_impact(p,p.weapon,world.actors[1])
 check(world.effects.back().attachment.get("shell_hit")==2,"shell impact profile selected")
 var charge=rocket.duplicate(true)
 charge.fullCharge={"visualFx":{"shot":"beam_rifle","fire":"beam","impact":"beam_gun"},"beamColor":"Blue"}
 var full=preload("res://scripts/core/developer_weapon_rules.gd").charged_weapon(charge)
 check(beam.bolt_color(full)==beam.COLORS.Blue and beam.long_pulse(full) and beam.bolt_color(charge).a==0,"full charge can use separate presentation")
func collect(node,out):
 for child in node.get_children():
  if child is Label:out.append(child.text)
  collect(child,out)
