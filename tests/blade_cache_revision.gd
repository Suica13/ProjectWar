extends SceneTree
func _initialize():call_deferred("run")
func run():
 create_timer(60).timeout.connect(func():quit(2))
 var s=root.get_node("Session");s.reset_formation();s.create_room();s.room.team_size=1;s.room.enemies=1
 var w=load("res://scripts/battle_world.gd").new();root.add_child(w);w.set_physics_process(false)
 var a=w.player;var fx=w.blade_trails
 fx.blade_cache.clear();var before:int=fx.runtime_scans;var layers:=0
 for entry in root.get_node("Catalog").entries:
  if entry.get("wip",false):continue
  a.configure(s.default_config(entry.id))
  for index in a.model.main_slots:
   var weapon:Dictionary=a.weapon_data(index)
   if weapon.get("combos",[]).is_empty() or float(weapon.get("damageComponents",{}).get("meleeBeam",0))+float(weapon.get("damageComponents",{}).get("beam",0))<=0:continue
   a.slot=index;a.visual.weapon_slot=index;a.visual.attack_clip=weapon.combos[0].get("clip","");a.visual.update_pose(0)
   for layer in a.visual.layers:
    if not ("Weapon" in str(layer.bone) or "Arm" in str(layer.bone)):continue
    var held=layer.get("visibleWhen",{}).get("heldWeapon")
    if held!=null and not (weapon.id==held if held is String else weapon.id in held):continue
    if held==null and not "Weapon" in str(layer.bone):continue
    var sprite:Sprite2D=a.visual.sprites[layer.name]
    if sprite.visible:fx.bounds(sprite);layers+=1
 var isolated:bool=not fx.blade_owner({"name":"Shield","visibleWhen":{"shieldVisible":true}},"saber") and not fx.blade_owner({"name":"rifle_NotUsing","equipmentOwners":["rifle"]},"saber")
 var attacks:=0
 for pair in [["RGM_79","BeamSaber"],["MS_06F2","HeatHawk"],["RX_77_2","RightArm"],["MS_06S","LeftFoot"]]:
  a.configure(s.default_config(pair[0]))
  a.presentation_active=true
  a.slot=int(a.model.main_slots[0])
  if pair[0]=="MS_06S":a.slot=a.weapon_ids.find("GBO2_Common_Kick_A_L")
  a.visual.weapon_slot=a.slot
  a.arsenal._begin_melee(a.slot,0)
  fx.records.clear()
  for frame in 15:
   a.arsenal.combo_age=float(a.arsenal.current_stage().hitStart)-0.1+frame/60.0
   fx.step(1.0/60)
  if fx.records.is_empty():continue
  for key in fx.records:
   if not str(key).contains(pair[1]):isolated=false
  if fx.records.values()[0].samples.size()>1:attacks+=1
 print("isolated trails=",isolated," attacks=",attacks)
 var scans:int=fx.runtime_scans-before
 print("BLADE CACHE layers=",layers," runtime_image_scans=",scans)
 w.queue_free();await process_frame;await process_frame
 quit(0 if layers>0 and scans==0 and isolated and attacks==4 else 1)
