extends SceneTree
const Store=preload("res://scripts/core/authored_catalog.gd")
var checks=0
var failures=0
var backups={}
func _initialize():call_deferred("run")
func check(ok,title):
 checks+=1;print("PASS: " if ok else "FAIL: ",title)
 if not ok:failures+=1
func protect(path):
 for suffix in ["",".bak",".tmp"]:
  var name=path+suffix;backups[name]=FileAccess.get_file_as_string(name) if FileAccess.file_exists(name) else null
func cleanup():
 for path in backups:
  if backups[path]==null:DirAccess.remove_absolute(path)
  else:
   var file=FileAccess.open(path,FileAccess.WRITE);file.store_string(backups[path]);file.close()
 root.get_node("Catalog").reload_authored()
func buttons(node)->Array:
 var list=[]
 for child in node.get_children():
  if child is Button:list.append(child)
  list.append_array(buttons(child))
 return list
func click(node,title):
 for b in buttons(node):
  if b.text==title:b.pressed.emit();return true
 return false
func run():
 create_timer(90).timeout.connect(func():cleanup();quit(99))
 var ui=load("res://scenes/developer/developer.tscn").instantiate();root.add_child(ui)
 while ui.session==null or not ui.session.ready_catalog:await process_frame
 var s=ui.session;var catalog=root.get_node("Catalog")
 check(s.weapon_templates.size()>300 and s.skill_templates.size()>8,"complete weapon and skill catalog")
 check(ui.toolbar.get_child_count()==6,"six requested toolbar actions")
 s.load_unit("RGM_79")
 ui.slot_kind="default_main";ui.slot_index=0;ui.selected_action="";ui.weapon_id=""
 var ranged=s.variant().main_slots.filter(func(index):return s.variant().weapons[int(index)].get("type")!="melee")
 var original_stats=s.preview_model().unit.duplicate(true)
 var edited_weapon_id=str(s.variant().weapons[int(ranged[0])].id)
 s.change_weapon(edited_weapon_id,["boostSpeedPenalty"],-20)
 s.change_weapon(edited_weapon_id,["turnSpeedPenalty"],-10)
 var effective=s.preview_model().unit
 check(effective.equipmentBoostSpeedPenalty==original_stats.equipmentBoostSpeedPenalty and effective.equipmentTurnSpeedPenalty==original_stats.equipmentTurnSpeedPenalty,"weapon slowdown is ignored")
 ui.page=1;ui.render()
 var adjustments=ui.middle.get_node("KitMobility")
 adjustments.find_child("boostSpeedDelta",true,false).value=25
 adjustments.find_child("turnSpeedDelta",true,false).value=-10
 effective=s.preview_model().unit
 check(effective.equipmentBoostSpeedPenalty==original_stats.equipmentBoostSpeedPenalty+25 and effective.equipmentTurnSpeedPenalty==original_stats.equipmentTurnSpeedPenalty-10,"signed kit modifiers reach preview")
 ui.page=0;ui.render()
 var badges={}
 for item in ui.middle.find_children("EffectiveMobility","Label",true,false):badges[str(item.get_meta("field"))]=item
 var movement=preload("res://scripts/ui/unit_statistics.gd").movement(effective)
 check(badges.size()==4 and badges["boostSpeed"].text.contains(str(roundi(float(movement[1])))) and badges["moveRotateSpeed"].text.contains(str(roundi(float(movement[2])))) and badges["boostRotateSpeed"].text.contains(str(roundi(float(movement[3])))),"editor shows current kit speed and turn penalties")
 s.weapon_changes.erase(edited_weapon_id)
 ui.render()
 for page in range(3):
  ui.page=page;ui.render();await process_frame;await process_frame
  check(ui.right.get_global_rect().end.x<=ui.size.x,"page %d fits viewport"%page)
  check(ui.radar.visible and not ui.slots.visible,"radar stays visible on all editor pages")
 check(not FileAccess.file_exists("res://scripts/editor/visual_workshop.gd") and not FileAccess.file_exists("res://scenes/tools/unit_editor.tscn"),"old editor and visual workshop removed")
 ui.page=1;ui.render();await process_frame
 check(ui.middle.get_node("WeaponList/Cards").get_child_count()==10,"scrolling weapon cards include five main three secondary shield and counter")
 check(buttons(ui.middle).all(func(b):return maxf(b.custom_minimum_size.x,b.size.x)>=40),"candidate and default buttons keep readable width")
 var baseline=s.variant().duplicate(true);var indices=ui.candidates()
 check(indices.size()==1,"kit slot has one fixed weapon")
 for variant in s.documents[s.current_unit].variants:s.ensure_loadout(variant)
 var before_kits=s.documents[s.current_unit].variants.duplicate(true)
 s.add_kit("测试新增套件")
 check(s.variant().name=="测试新增套件" and s.documents[s.current_unit].variants.size()==before_kits.size()+1,"new kit clones selected configuration")
 s.variant().cost=999
 check(s.documents[s.current_unit].variants[0].cost==before_kits[0].cost,"new kit independent of source")
 s.delete_kit()
 check(s.documents[s.current_unit].variants==before_kits,"delete kit restores original variants")
 s.kit_index=0;ui.render()
 var tiger=s.Store.resolve(s.Store.read("res://data/units/MS_07A.json"))
 check(tiger.variants.size()==2,"Gouf A anti air kit removed")
 var kit_count=s.documents[s.current_unit].variants.size()
 check(ui.get_node("Margin/Layout/Body/Left/KitRow/Kit").item_count==kit_count,"developer lists every kit")
 var other=s.documents[s.current_unit].variants[1].duplicate(true)
 var alternative=(int(indices[0])+1)%s.variant().weapons.size()
 ui.set_candidates([str(s.variant().weapons[alternative].id)])
 check(ui.candidates()==[alternative],"developer replaces complete kit slot")
 check(s.documents[s.current_unit].variants[1]==other,"editing one kit preserves another")
 s.reset();check(not s.pending(),"reset clears kit edits")
 ui.page=2;ui.render();var before=s.variant().unit.abilities.size();click(ui.middle,"＋ 添加技能")
 var id=""
 for key in s.skill_templates:
  if not s.variant().unit.abilities.any(func(a):return a.id==key):id=key;break
 ui.picker_callback.call(id);ui.picker.hide()
 check(s.variant().unit.abilities.size()==before+1,"skill picker adds real skill template")
 check(s.variant().unit.abilities[-1].id==id,"added skill retains runtime ID")
 ui.skill_index=before;ui.render()
 check(click(ui.middle,"删除"),"skill delete button exists")
 check(s.variant().unit.abilities.size()==before,"skill delete updates document")
 s.reset();ui.page=0;ui.render();ui.choose_unit(true)
 ui.picker_callback.call("MS_06F");ui.picker.hide()
 check(ui.comparison=="MS_06F" and s.current_unit=="RGM_79","compare selector does not replace edited unit")
 var wid="Common_DoubleVulcan_MS";var bullet="DeveloperTestBullet";var fixture="DeveloperTestUnit"
 for path in [Store.ROOT+"/global_weapons/"+wid+".json",Store.ROOT+"/projectiles/"+bullet+".json",Store.ROOT+"/units/"+fixture+".json"]:protect(path)
 var doc=s.documents.RGM_79.duplicate(true);doc.id=fixture
 doc.variants[0].boostSpeedDelta=25;doc.variants[0].turnSpeedDelta=-7
 for v in doc.variants:v.unit.id=fixture;v.unit.name="Developer test fixture"
 s.documents[fixture]=doc;s.current_unit=fixture;s.variant().unit.stats.hp=41234;s.variant().unit.tackleGrade=2;s.touch_unit()
 # Reproduce a legacy draft whose candidate arrays disagree with fixed kit slots.
 s.variant().loadout.default_main=[0,1,2];s.variant().loadout.main_options=[]
 check(Store.validate(doc).is_empty(),"legacy candidate mismatch cannot block fixed kit save")
 for kind in ["default_main","default_secondary"]:
  ui.slot_kind=kind
  var slots=s.variant()["main_slots" if kind=="default_main" else "secondary_slots"]
  var original=slots.duplicate();ui.slot_index=slots.size()
  ui.set_candidates([str(s.variant().weapons[0].id)])
  check(slots.size()==original.size()+1 and slots[-1]==0,"append fixed slot "+kind)
  ui.set_candidates([str(s.variant().weapons[1].id)])
  check(slots[-1]==1,"replace fixed slot "+kind)
  ui.set_candidates([])
  check(slots==original,"remove fixed slot "+kind)
 var invalid=doc.duplicate(true);invalid.variants[0].main_slots=[999999]
 check(not Store.validate(invalid).is_empty(),"invalid actual slot still rejected")
 s.change_damage(wid,8123);s.change_dp(wid,222);s.change_bullet(wid,bullet,["tuning","speed"],1234);s.save_all()
 check(not s.pending(),"validated unit and shared weapon drafts saved")
 var saved=JSON.parse_string(FileAccess.get_file_as_string(Store.ROOT+"/units/"+fixture+".json"))
 check(saved.variants[0].get("boostSpeedDelta")==25 and saved.variants[0].get("turnSpeedDelta")==-7,"kit modifiers survive save")
 check(saved.variants[0].main_slots==doc.variants[0].main_slots,"saved fixed slots round trip")
 check(not saved.variants[0].loadout.has("main_options"),"saved kit removes obsolete candidate data")
 check(catalog.definition(fixture).data.variants.size()==doc.variants.size(),"saving preserves all kits")
 var model=catalog.model({"unit":fixture,"kit":str(s.variant().id)})
 check(model.unit.stats.hp==41234 and model.unit.tackleGrade==2,"saved unit properties loaded by game")
 for user in s.weapon_users[wid].slice(0,2):
  model=catalog.model({"unit":user});var found=false
  for w in model.weapons:
   if w.id==wid:found=w.damage==8123 and w.nativePayload.DpDamage==222 and w.tuning.speed==1234
  check(found,"shared weapon exact damage DP and projectile speed applied to "+user)
 s.variant().unit.stats.hp=-1;s.touch_unit();s.save_all()
 check(s.pending() and s.status.text.begins_with("未保存"),"invalid unit rejected without discarding drafts")
 cleanup();ui.queue_free();await process_frame;await process_frame
 print("DEVELOPER CHECKS: ",checks," FAILURES: ",failures);quit(0 if failures==0 else 1)
