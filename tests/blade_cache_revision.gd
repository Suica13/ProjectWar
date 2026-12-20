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
   # Mirror the visual clock advance performed by actor.tick before trail sampling.
   a.visual.advance_animation(1.0/60)
   fx.step(1.0/60)
  if fx.records.is_empty():continue
  for key in fx.records:
   if not str(key).contains(pair[1]):isolated=false
  if fx.records.values()[0].samples.size()>1:attacks+=1
 print("isolated trails=",isolated," attacks=",attacks)
 var scans:int=fx.runtime_scans-before
 print("BLADE CACHE layers=",layers," runtime_image_scans=",scans)
 var stowed_ok:=test_commander_boost(a,s)
 print("COMMANDER SABER stowed during boost=",stowed_ok)
 var energy_ok:=test_energy_saber(a,s)
 print("ENERGY SABER draw, inertia, re-equip and pooled sprite cleanup=",energy_ok)
 w.queue_free();await process_frame;await process_frame
 quit(0 if layers>0 and scans==0 and isolated and attacks==4 and energy_ok and stowed_ok else 1)

func test_commander_boost(a,session) -> bool:
 for kit in ["kit_0","kit_1","kit_2"]:
  a.configure(session.default_config("RGM_79_Commander",kit))
  a.entry_remaining=0;a.presentation_active=true
  var v=a.visual
  a.slot=a.model.main_slots[0];v.weapon_slot=a.slot
  v.update_pose(0.01);v.update_pose(0.2)
  if v.energy_sabers.size()!=2:return false
  if v.sprites.Body_BeamSaberL.visible or v.sprites.Body_BeamSaberR.visible:return false
  a.slot=a.model.main_slots[1];v.weapon_slot=a.slot
  a.velocity=Vector2.from_angle(a.facing)*180
  v.moving=true;v.boosting=true
  for frame in 30:
   v.update_pose(1.0/60)
   if not v.energy_sabers.is_empty():return false
   for layer in v.active_layers:
    if v.last_texture_paths[layer.name].ends_with("/EF_BeamSaber.png"):return false
  if not v.sprites.Body_BeamSaberL.visible or not v.sprites.Body_BeamSaberR.visible:return false
  # An animation display index alone must never draw an unequipped pair.
  var state:Dictionary=v.last_visibility.duplicate()
  state.weaponDisplayIndex=2
  for key in ["EF_BeamSaber_Double_AALDF","EF_BeamSaber_Double_AALDF_L"]:
   if v.layer_visible(v.layer_specs[key],state):return false
 return true

func test_energy_saber(a, session) -> bool:
 a.configure(session.default_config("RX_79_G"))
 a.entry_remaining=0;a.presentation_active=true
 var visual=a.visual
 var rifle:int=a.model.main_slots[1]
 var blade:int=a.model.main_slots[0]
 visual.weapon_slot=rifle;visual.update_pose(0.01)
 if not visual.energy_sabers.is_empty():return false
 visual.weapon_slot=blade;visual.update_pose(0.01)
 if visual.energy_sabers.is_empty():return false
 var saber=visual.energy_sabers.values()[0]
 var sprite:Sprite2D=saber.sprite
 if saber.shape.x!=0 or sprite.material==null:return false
 visual.update_pose(0.075)
 if not is_equal_approx(saber.shape.x,0.5):return false
 visual.update_pose(0.08)
 if saber.shape.x!=1:return false
 for i in 7:
  visual.rotation+=0.25;saber.sample(visual.clock+(i+1)/60.0,true)
 if absf(saber.shape.y)<0.65 or absf(saber.shape.y)>saber.MAX_BEND:return false
 if saber.centers[0]!=Vector2(0,12):return false
 var length:=0.0
 for i in range(1,saber.centers.size()):
  if saber.centers[i].y>=saber.centers[i-1].y:return false
  length+=saber.centers[i].distance_to(saber.centers[i-1])
 if absf(length-47)>0.01 or not (absf(saber.centers[-1].x)>10 and absf(saber.centers[-1].x)<15):return false
 a.stun_remaining=0.5
 visual.clock=0;visual.state_clip="Common_Daze"
 visual.update_pose(0.0)
 if not saber.strip.visible or saber.shape!=Vector2(1,0) or absf(saber.centers[-1].x)>0.01:return false
 a.stun_remaining=0
 visual.rotation+=0.25;saber.sample(visual.clock+0.02,true)
 if is_zero_approx(saber.shape.y):return false
 visual.dead=true;visual.clock=0;visual.update_pose(0)
 if sprite.material==null or not saber.strip.visible or saber.shape!=Vector2(1,0):return false
 visual.dead=false
 visual.weapon_slot=rifle;visual.update_pose(0.01)
 if sprite.material!=null or not visual.energy_sabers.is_empty():return false
 visual.weapon_slot=blade;visual.update_pose(0.01)
 if visual.energy_sabers.is_empty() or visual.energy_sabers.values()[0].shape.x!=0:return false
 var drawing=visual.energy_sabers.values()[0]
 visual.update_pose(0.075)
 a.stun_remaining=0.5;visual.clock=0;visual.update_pose(0)
 if not is_equal_approx(drawing.shape.x,0.5) or not drawing.strip.visible:return false
 visual.update_pose(0.08)
 if drawing.shape!=Vector2(1,0):return false
 a.configure(session.default_config("MS_06F2"))
 return visual.energy_sabers.is_empty() and sprite.material==null
