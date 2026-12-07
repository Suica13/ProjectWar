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
 for page in range(3):
  ui.page=page;ui.render();await process_frame;await process_frame
  check(ui.right.get_global_rect().end.x<=ui.size.x,"page %d fits viewport"%page)
  check(ui.radar.visible==(page!=1),"preview/radar replaced by weapon slots only on weapon page")
 check(not FileAccess.file_exists("res://scripts/editor/visual_workshop.gd") and not FileAccess.file_exists("res://scenes/tools/unit_editor.tscn"),"old editor and visual workshop removed")
 ui.page=1;ui.render();await process_frame
 check(ui.slots.get_child_count()==10,"five main three secondary shield and counter buttons")
 check(buttons(ui.middle).all(func(b):return maxf(b.custom_minimum_size.x,b.size.x)>=40),"candidate and default buttons keep readable width")
 var baseline=s.variant().duplicate(true);var indices=ui.candidates()
 check(indices.size()>1,"GM slot exposes alternate candidates")
 var alternative=int(indices[1]);s.set_slot_default("default_main",0,alternative,true)
 check(int(s.variant().loadout.ai_default_main[0])==alternative,"AI default editable independently")
 check(int(s.variant().loadout.default_main[0])==int(baseline.loadout.default_main[0]),"AI change preserves player default")
 s.set_slot_default("default_main",0,alternative,false)
 check(int(s.variant().main_slots[0])==alternative,"player default writes runtime slot")
 ui.remove_candidate(alternative)
 check(not alternative in ui.candidates(),"candidate removed from selected slot")
 check(ui.candidates().has(int(s.variant().loadout.ai_default_main[0])),"removed default falls back for AI")
 s.reset();check(s.variant().loadout.default_main==baseline.loadout.default_main and not s.pending(),"reset restores saved defaults and clears drafts")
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
 for v in doc.variants:v.unit.id=fixture;v.unit.name="Developer test fixture"
 s.documents[fixture]=doc;s.current_unit=fixture;s.variant().unit.stats.hp=41234;s.variant().unit.tackleGrade=2;s.touch_unit()
 s.change_damage(wid,8123);s.change_dp(wid,222);s.change_bullet(wid,bullet,["tuning","speed"],1234);s.save_all()
 check(not s.pending(),"validated unit and shared weapon drafts saved")
 var model=catalog.model({"unit":fixture})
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
