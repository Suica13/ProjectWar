extends SceneTree
const Rules=preload("res://scripts/core/developer_weapon_rules.gd")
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
 ui.page=1;ui.render();await process_frame
 var controls=[];collect(ui.right,controls)
 var play=[]
 for control in controls:
  if control is Button and control.text=="播放" and not control.disabled:play.append(control)
 check(play.size()>=2,"attack reload and melee stages expose preview controls")
 play[0].pressed.emit();check(ui.preview_button==play[0] and play[0].text=="停止","play starts")
 var first=ui.preview_clip
 await create_timer(0.12).timeout
 check(ui.preview_age>0 and ui.preview.viewport.render_target_update_mode==SubViewport.UPDATE_ALWAYS,"preview advances and renders continuously")
 play[1].pressed.emit();check(ui.preview_button==play[1] and play[0].text=="播放","another play button replaces previous loop")
 play[1].pressed.emit();check(ui.preview_clip.is_empty() and play[1].text=="播放","same play button stops")
 play[0].pressed.emit();ui.render();check(ui.preview_clip.is_empty(),"rebuilding inspector stops stale preview")
 var id=""
 for key in ui.session.weapon_templates:
  var spec: Dictionary = ui.session.weapon(key)
  # A two-stage projectile editor has different controls from a charged
  # melee or sustained beam, all of which have chargeSeconds.
  if float(spec.get("chargeSeconds",0))>0 and spec.get("combos",[]).is_empty() and not spec.has("irradiation"):
   id=key
   break
 check(not id.is_empty(),"existing charged weapon discovered")
 ui.clear(ui.right);load("res://scripts/developer/weapon_fields.gd").build(ui,id)
 controls.clear();collect(ui.right,controls)
 check(controls.any(func(c):return c is Label and c.text=="第一阶段 · 未满蓄力") and controls.any(func(c):return c is Label and c.text=="第二阶段 · 满蓄力"),"both charge stage forms present")
 check(controls.any(func(c):return c is Label and "完整锁定时间" in c.text)==(load("res://scripts/core/launcher_rules.gd").kind(ui.session.weapon(id))=="guided"),"lock duration follows weapon type")
 var launcher=null
 var bullet_kind=null
 for control in controls:
  if control is OptionButton and control.item_count==5 and control.get_item_text(0)=="单发":launcher=control
  if control is OptionButton and control.item_count==15 and control.get_item_text(0)=="机枪弹":bullet_kind=control
 check(launcher!=null and bullet_kind!=null,"bound launcher and projectile type controls available")
 check(not controls.any(func(c):return is_instance_valid(c) and c is Label and c.text=="子弹散布角度"),"scatter belongs to launcher instead of charge projectile stage")
 var base=ui.session.weapon(id).duplicate(true)
 base.fullCharge={"damageComponents":{"beam":999.0,"beamAP":111.0},"damage":1110.0,"dpDamage":321.0,"clip":"Common_Melee_F","tuning":{"speed":123.0,"lifetime":4.0},"projectile":{"texture":"stage.png","spreadAngle":0.2,"trackingSeconds":3.0,"homingTurnRate":2.0},"heat":{"perShot":77.0}}
 var full=Rules.charged_weapon(base)
 check(full.damageComponents.beam==999 and full.damageProfile.direct.dp==321,"full charge damage and DP override")
 check(full.tuning.speed==123 and full.tuning.lifetime==4 and full.projectile.texture=="stage.png","full charge projectile overrides")
 check(full.heat.perShot==77 and full.clip=="Common_Melee_F","full charge heat and animation override")
 check(base.tuning.speed!=123,"full charge leaves first stage intact")
 var session=root.get_node("Session");session.reset_formation();session.create_room()
 var world=load("res://scripts/battle_world.gd").new();root.add_child(world);world.set_physics_process(false);world.ai_enabled=false
 var actor=world.player;var index=int(actor.model.main_slots[1])
 var w=actor.arsenal.weapon(index);w.clear();w.merge(base,true);w.erase("combos");w.erase("mortar");w.erase("counter")
 actor.hp=10000;actor.stun_remaining=0;actor.guarding=false;actor.ammo[index]=10
 actor.arsenal.jobs.clear();actor.arsenal.weapon_ready[index]=0;actor.arsenal.reloads[index]=0;actor.arsenal.locked[index]=false
 check(actor.arsenal.trigger(index,true),"charged attack accepted by combat controller")
 check(not actor.arsenal.jobs.is_empty() and actor.arsenal.jobs[0].payload.tuning.speed==123 and actor.visual.attack_clip=="Common_Melee_F","real queued shot uses full stage and matching animation")
 world.queue_free();ui.queue_free();await process_frame
 print("CHARGE ANIMATION CHECKS ",checks," FAILURES ",failures);quit(failures)
func collect(node,output):
 for child in node.get_children():output.append(child);collect(child,output)
