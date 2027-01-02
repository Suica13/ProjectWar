extends SceneTree
var failed := 0
var session
var actor
var shots := []
func _initialize():call_deferred("run")
func check(ok:bool,title:String):
 print("PASS: " if ok else "FAIL: ",title)
 if not ok:failed+=1
func equip(id:String,kit:String=""):
 actor.configure(session.default_config(id,kit))
 actor.presentation_active=true
 actor.entry_remaining=0
 actor.facing=0
 actor.order_aim=Vector2.RIGHT
 actor.order_target=actor.position+Vector2(500,0)
 actor.order_fire=false
 actor.order_secondary=false
 actor.stun_remaining=0
 actor.visual.rotation=0
 actor.visual.update_pose(0)
 shots.clear()
func layers(pattern:String):
 var active=[]
 for key in actor.visual.sprites:
  if pattern in key and actor.visual.sprites[key].visible:active.append(key)
 return active
func select_main(i:int):
 actor.slot=int(actor.model.main_slots[i])
 actor.visual.weapon_slot=actor.slot
 actor.visual.pose_valid=false
 actor.visual.update_pose(0.05)

func check_mount(slot:int,barrel:int,layer:String,point:Vector2):
 var pos=actor.visual.muzzle_position(slot,barrel)
 var sprite=actor.visual.sprites[layer]
 var expected=sprite.to_global(point)+Vector2(0,actor.elevation)
 check(sprite.visible and pos.distance_to(expected)<0.01,actor.weapon_data(slot).id+" muzzle "+layer+" "+str(sprite.to_local(pos-Vector2(0,actor.elevation))))

func check_dom_and_flight(world):
 for kits in [["bazooka","kit_1"],["machine_gun","kit_0"]]:
  equip("MS_09",kits[0])
  var dom=actor.model
  equip("YMS_09",kits[1])
  var proto=actor.model
  check(proto.unit.id=="YMS_09" and proto.kit==kits[1] and proto.unit.combatRole=="general","prototype identity and role "+kits[1])
  check(proto.cost==dom.cost+50 and proto.unit.stats.hp==dom.unit.stats.hp,"prototype cost "+str(proto.cost)+" and durability")
  check(proto.weapons==dom.weapons and proto.main_slots==dom.main_slots and proto.secondary_slots==dom.secondary_slots,"prototype armament "+kits[1])
  # Recovery time is shared. Absolute rates scale with each kit's capacity.
  var drive_profiles: Array = []
  for unit in [dom.unit,proto.unit]:
   var drive:Dictionary=unit.duel.duplicate()
   check(is_equal_approx(drive.boostRecoverSpeed * 7.5,unit.boostCapacity) and is_equal_approx(drive.boostOverHeatRecoverSpeed * 5.0,unit.boostCapacity),unit.id+" boost timings "+kits[1])
   drive.erase("boostRecoverSpeed")
   drive.erase("boostOverHeatRecoverSpeed")
   drive_profiles.append(drive)
  check(drive_profiles[0]==drive_profiles[1],"prototype duel "+kits[1])
  for key in ["mobility","attackBonuses","boostCapacity","defenses"]:
   check(proto.unit.get(key)==dom.unit.get(key),"prototype "+key+" "+kits[1])
  check(actor.visual.last_texture_paths.get("Body","").contains("/YMS_09/"),"prototype body texture")
  check(actor.abilities.has_passive("hover_movement") and actor.abilities.try_evade(),"prototype hover and emergency evasion")
 equip("MS_07H8")
 actor.position=world.camera.position
 for enabled in [true,false]:
  actor.order_flight=true
  actor.abilities.step(0.01)
  var effect=world.effects.back()
  check(actor.abilities.flying==enabled and effect.asset=="Light_75_NotAttached" and effect.attachment.get("opacity")==0.5,"flight flash "+str(enabled))
  actor.order_flight=false
  actor.abilities.step(0.6)
 world._feedback(actor,"ability",{"type":"transform","effect":"Light_75_NotAttached"})
 check(world.effects.back().attachment.get("opacity",1.0)==1.0,"unrelated form flash stays at full strength")

func check_axes(inward:String):
 var visible=layers("HeatHawk")
 check(visible.size()==2,"one axe per hand")
 for side in ["R","L"]:
  var key="ZN_HeatHawk_ACT_Double_"+side+("_Swing" if side==inward else "")
  var expected=(-1 if side=="R" else 1)*(-1 if side==inward else 1)
  check(key in visible and signf(actor.visual.sprites[key].transform.determinant())==expected,"axe orientation "+key)
  var sprite=actor.visual.sprites[key]
  var arm=actor.visual.sprites["Arm"+side]
  var grip=arm.to_local(sprite.to_global(Vector2(-5,8.5)))
  check(grip.distance_to(Vector2(5.25 if side=="R" else -5.25,-10.325))<0.1,"axe stays in hand "+str(grip))

func check_new_gear():
 for id in ["RX_75","RX_75R"]:
  equip(id)
  var mass=id=="RX_75R"
  var tip=-29.5 if mass else -31.5
  actor.visual.rotation=0.84
  actor.order_move=Vector2.RIGHT
  actor.order_boost=true
  actor.motor.step(1.0/60)
  check(actor.boosting,id+" boost starts")
  actor.order_boost=false
  actor.order_move=Vector2.ZERO
  select_main(1)
  check_mount(actor.slot,0,"ArmR",Vector2(5.5,-17))
  check_mount(actor.slot,1,"ArmL",Vector2(-5.5,-17))
  for j in 2:check_mount(actor.secondary_slot,j,"Body_Cannon",Vector2(-6 if j==0 else 6,tip))
  select_main(2)
  actor.position=Vector2(4000,3000)
  actor.facing=0
  check(actor.arsenal.request_artillery(actor.slot,actor.position+Vector2(1200,0)),id+" deploy mortar")
  actor.arsenal.artillery_age=2.4
  actor.visual.update_pose(0)
  for j in 2:check_mount(actor.slot,j,"Mortar_Body_Cannon" if mass else "Body_Cannon",Vector2(6 if j==0 else -6,tip))
  if mass:
   check(actor.visual.sprites.Mortar_Body.visible and not actor.visual.sprites.Body.visible,"deployed hull")
   check(actor.visual.current_pose==actor.visual.pose_for("RX75R_Mortar_Recoil",0.3,false),"mortar recoil follows schedule")
  actor.arsenal.step(9)
  actor.visual.update_pose(0)
  check(actor.visual.sprites.Body.visible and not actor.visual.visibility_state().artilleryActive,id+" mortar recovery")
 for id in ["MS_07B3","MS_07H8"]:
  equip(id)
  var gun=actor.weapon_data(actor.weapon_ids.find("ZN_MS_07B3_Minigun"))
  check(ResourceLoader.exists(gun.get("sound",{}).get("file","")),id+" minigun audio")
  check_mount(actor.weapon_ids.find("ZN_MS_07B3_HandMG"),0,"ArmL",Vector2(-8.5,-16))
 equip("MS_07H8")
 actor.abilities.flying=true
 actor.visual.moving=true
 actor.visual.boosting=false
 actor.visual.play_attack("Common_Shoot_A_L")
 actor.visual.update_pose(0.1)
 var flight=actor.visual.pose_for("OnMoving",actor.visual.clock)
 for bone in ["LeftLeg","RightLeg","LeftFoot","RightFoot"]:
  check(actor.visual.current_pose.get(bone,{})==flight.get(bone,{}),"flight shot "+bone)
 equip("MS_07H8")
 select_main(0)
 check(actor.weapon_data().combos.size()==2 and actor.weapon_data().combos.back().clip=="Common_Melee_F","H8 AF")
 actor.arsenal.trigger(actor.slot)
 for age in [0.1,0.24,0.4]:
  actor.arsenal.combo_age=age
  actor.visual.update_pose(0)
  var sword=actor.visual.sprites["ZN_HeatSword_MS_07H8_A_Step2"]
  var palm=actor.visual.sprites["ArmR"].to_local(sword.to_global(Vector2(0,16)))
  check(sword.visible and palm.distance_to(Vector2(5,-10))<1.5,"H8 A grip "+str(palm))
 for kit in ["kit_0","kit_1"]:
  equip("MS_11",kit)
  select_main(0)
  var axe=actor.weapon_data()
  check(axe.id=="ZN_HeatHawk_AF" and axe.combos.size()==2,"AF heat hawk "+kit)
  check(actor.arsenal.trigger(actor.slot),"AF attack "+kit)
  for prefix in ["Common_Melee_A","Common_Melee_F"]:
   actor.arsenal.combo_age=0.24
   actor.visual.update_pose(0)
   var clip=actor.visual.attack_clip
   check(clip.begins_with(prefix) and actor.model.animations.has(clip) and layers("HeatHawk").size()==1,"single axe swing "+clip)
   actor.arsenal.combo_buffered=true
   actor.arsenal.step(0.34)
  equip("MS_11",kit)
  check(actor.abilities.try_evade(),"Act Zaku evades "+kit)
  equip("MS_11S",kit)
  select_main(0)
  check(actor.weapon_data().id=="ZN_HeatHawk_ACT_Double" and layers("HeatHawk").size()==2,"dual axes "+kit+" "+str(layers("HeatHawk")))
  check_axes("")
  var preview=load("res://scripts/gm_visual.gd").new()
  preview.model=actor.model
  preview.weapon_slot=actor.slot
  root.add_child(preview)
  for clip in ["Common_Melee_A","Common_Melee_A_L","Common_Melee_Double_F",""]:
   preview.attack_clip=clip
   preview.current_pose=preview.pose_for("Common_Idle" if clip.is_empty() else clip,0.24,false)
   preview.apply_pose()
   for hand in ["R","L"]:
    var flipped=clip==("Common_Melee_A" if hand=="R" else "Common_Melee_A_L")
    var key="ZN_HeatHawk_ACT_Double_"+hand
    check(preview.sprites[key+"_Swing"].visible==flipped and preview.sprites[key].visible!=flipped,"preview "+clip+" "+hand)
  preview.queue_free()
  for stage in actor.weapon_data().get("combos",[]):check(actor.model.animations.has(stage.clip),"dual axe clip "+stage.clip)
  select_main(1)
  check(layers("HeatHawk").is_empty() and actor.visual.energy_sabers.is_empty(),"ranged weapon hides axe "+kit)
  if actor.model.main_slots.size()<3:
   check(false,"missing third weapon")
   continue
  select_main(2)
  check(actor.weapon_data().id=="EF_BeamSaber_F_Yellow" and actor.visual.energy_sabers.size()==1 and layers("HeatHawk").is_empty(),"yellow blade "+kit+" "+str(layers("Saber")))
  actor.visual.update_pose(0.2)
  if not actor.visual.energy_sabers.is_empty():
   var blade=actor.visual.energy_sabers.values()[0]
   check(blade.shape.x==1 and is_equal_approx(blade.centers[-1].y,-35.0),"yellow blade fully extended")
  select_main(0)
  check(actor.arsenal.trigger(actor.slot),"double axe attack")
  for stage in ["Common_Melee_A","Common_Melee_A_L","Common_Melee_Double_F"]:
   actor.arsenal.combo_age=0.24
   actor.visual.update_pose(0)
   check(actor.visual.attack_clip==stage and layers("HeatHawk").size()==2,"dual axe swing "+stage)
   check_axes("R" if stage=="Common_Melee_A" else "L" if stage=="Common_Melee_A_L" else "")
   actor.arsenal.combo_buffered=true
   actor.arsenal.step(0.34)
 for kit in ["kit_0","kit_1","kit_2"]:
  equip("RGM_79_Commander",kit)
  select_main(0)
  check(layers("Body_BeamSaber").is_empty() and actor.visual.energy_sabers.size()==2,"both backpack slots empty "+kit+" "+str(layers("Saber")))
  select_main(1)
  check(layers("Body_BeamSaber").size()==2,"both sabers stowed "+kit)

func run():
 session=root.get_node("Session")
 session.reset_formation();session.create_room();session.room.team_size=1;session.room.enemies=1
 var world=load("res://scripts/battle_world.gd").new()
 root.add_child(world)
 world.ai_enabled=false;world.set_physics_process(false)
 actor=world.player
 actor.fired.connect(func(_a,p,_v,w):shots.append([p,w.id]))
 for kit in ["kit_0","kit_1"]:
  equip("MS_05",kit)
  var base=actor.model
  equip("MS_05S",kit)
  var commander=actor.model
  check(commander.unit.id=="MS_05S" and commander.unit.materials.icon!=base.unit.materials.icon and commander.unit.materials.textures.has("MS_05S_Head_1.png"),"commander keeps its own visuals")
  # The editor may explicitly serialize a zero SP defense on a saved variant.
  for kind in ["shell","beam","melee","dp","sp"]:
   var zero={"flat":0.0,"percent":0.0}
   check(commander.unit.defenses.get(kind,zero)==base.unit.defenses.get(kind,zero),"matching defense "+kind)
  for key in ["stats","attackBonuses","mobility","duel","boostCapacity","abilities","equipmentBoostSpeedPenalty","equipmentTurnSpeedPenalty"]:
   check(commander.unit.get(key)==base.unit.get(key),"MS_05S "+kit+" "+key)
  check(commander.cost==base.cost and commander.main_slots==base.main_slots and commander.secondary_slots==base.secondary_slots and commander.weapons==base.weapons,"matching weapons and cost "+kit)
  check(actor.visual.sprites["Head"].texture!=null,"commander head renders "+kit)
 equip("MS_06R_3S")
 for slot in actor.model.main_slots:
  actor.slot=slot;actor.visual.weapon_slot=slot;actor.visual.pose_valid=false;actor.visual.update_pose(0.1)
  var visible=layers("HeatSaber")
  check(visible.size()==1 and ("Body_HeatSaber" in visible)==(actor.weapon_data().type!="melee"),"R3S "+actor.weapon_data().id+" "+str(visible))
 equip("RGM_79_G_SP")
 var gm=actor.weapon_data(4)
 for kit in ["kit_2","special_ZN_LongRangeBeamSniperRifle_Sniper_Aim"]:
  equip("MS_05SP",kit)
  var z=actor.weapon_data(4)
  for key in ["damage","damagePerShot","damageComponents","damageProfile","heat","tuning","scopeViewMultiplier","scopeExtraPercent","energyCost","parameters"]:
   check(gm.get(key)==z.get(key),"sniper "+kit+" "+key)
  check(z.hitEffect.ends_with("Yellow") and z.muzzleEffects[0].ends_with("Yellow") and load("res://scripts/components/beam_batch.gd").bolt_color(z).is_equal_approx(Color("ffe16b")),"sniper yellow "+kit+" "+str(z.muzzle))
 for id in ["MS_07B3","MS_07H8","EMS_10"]:
  equip(id)
  var i=actor.weapon_ids.find("ZN_Panzerfaust_Orange" if id=="EMS_10" else "ZN_MS_07B3_Minigun")
  var a=actor.arsenal
  check(i>=0 and actor.shield_hp>0 and a.trigger(i),id+" live shield permits fire")
  var layer=actor.parts.shield_layer
  var path=actor.visual.last_texture_paths[layer]
  var muzzle=actor.visual.muzzle_position(i)
  actor.shield_hp=0
  actor.visual.shield_visible=false
  actor.visual.update_pose(0)
  if id!="EMS_10":
   var shot=actor.weapon_data(i)
   check(shot.damageComponents.shell==900 and shot.damageProfile.direct.dp==50 and is_equal_approx(shot.tuning.interval,0.075),id+" 900 shell / 50 DP / 0.075")
   check(actor.visual.sprites[layer].visible and actor.visual.last_texture_paths[layer]==path.get_basename()+"_Damaged.png",id+" damaged shield texture")
   check(muzzle.is_equal_approx(actor.visual.muzzle_position(i)),id+" unchanged muzzle")
   var before=actor.ammo[i]
   a.step(0.8);a.weapon_ready[i]=0
   check(shots.size()==1 and actor.ammo[i]==before-1 and a.trigger(i) and load("res://scripts/ai/combat.gd").operable(actor,i),id+" broken shield permits queued shots, new shots and AI")
   actor.restore();actor.visual.update_pose(0)
   check(actor.visual.last_texture_paths[layer]==path and actor.shield_hp>0,id+" intact shield restored")
   continue
  var ammo=actor.ammo[i]
  a.step(0.8);a.weapon_ready[i]=0
  check(shots.is_empty() and actor.ammo[i]==ammo and not a.trigger(i) and not load("res://scripts/ai/combat.gd").operable(actor,i),id+" broken shield blocks queued shots and AI")
  actor.slot=0;a.switch_to(i)
  check(actor.slot==i and a.damage_blocked(i),id+" can select but cannot use broken weapon")
  var old_slots=actor.model.secondary_slots
  var fallback=actor.model.main_slots.filter(func(slot):return not a.shield_blocked(slot))[0]
  actor.model.secondary_slots=[i,fallback]
  actor.secondary_slot=i
  a.cycle_secondary()
  check(actor.secondary_slot==fallback,id+" switch away from broken secondary")
  a.cycle_secondary()
  check(actor.secondary_slot==i,id+" can reselect broken secondary")
  actor.model.secondary_slots=old_slots
  actor.restore()
  check(not a.shield_blocked(i),id+" redeploy")
 for id in ["MS_07H","MS_07H8"]:
  equip(id)
  actor.order_flight=true
  for n in 60:
   actor.abilities.step(1.0/60)
   actor.motor.step(1.0/60)
  check(is_equal_approx(actor.boost_heat,1.0),id+" one second flight "+str(actor.boost_heat))
  actor.order_flight=false
 equip("MS_10","kit_2")
 for slot in [4,6]:
  actor.slot=slot;actor.visual.weapon_slot=slot;actor.visual.pose_valid=false;actor.visual.update_pose(0.1)
  check(layers("ZN_MS_10_MS_MS").size()==1,"Pezun "+actor.weapon_data().id+" "+str(layers("ZN_MS_10_MS_MS")))
 equip("RX_75")
 var launcher=actor.weapon_ids.find("EF_RX_75_MS")
 var ammo_start=actor.ammo[launcher]
 check(actor.arsenal.trigger(launcher),"RX75 missiles")
 var prev=0
 var separate=true
 for n in 90:
  actor.arsenal.step(1.0/60)
  if shots.size()>prev+1:separate=false
  prev=shots.size()
 check(separate and shots.size()==10 and ammo_start-actor.ammo[launcher]==10,"ten staggered shots from one magazine")
 for n in shots.size():
  check(signf(shots[n][0].y-actor.position.y)==(1 if n%2==0 else -1),"missile side "+str(n))
 for id in ["RX_75","RX_75R"]:
  equip(id)
  actor.slot=int(actor.model.main_slots[0])
  check(actor.arsenal.trigger(actor.slot),id+" melee trigger")
  var arm=actor.visual.sprites["ArmR"]
  actor.arsenal.combo_age=0.1;actor.visual.update_pose(0)
  var start=arm.rotation
  actor.arsenal.combo_age=0.4;actor.visual.update_pose(0)
  check(absf(angle_difference(start,arm.rotation))>0.5,id+" arm swing "+str([actor.visual.attack_clip,start,arm.rotation]))
  actor.arsenal.combo_buffered=true
  actor.arsenal.step(0.16)
  check(actor.weapon_data().id=="Common_Cqb_A" and actor.weapon_data().combos.size()==1 and actor.arsenal.combo==0,id+" single A attack")
 for kit in ["kit_2","kit_4"]:
  equip("RX_77_2",kit)
  actor.slot=int(actor.model.main_slots[0])
  var attack=actor.weapon_data()
  check(actor.model.kit==kit and attack.id=="CloseCombat_AF" and attack.combos.size()==2,"Guncannon AF "+kit)
  check(actor.arsenal.trigger(actor.slot) and actor.visual.attack_clip=="Common_Melee_A","Guncannon starts with A "+kit)
  actor.arsenal.combo_buffered=true
  actor.arsenal.step(0.6)
  check(actor.arsenal.combo==1 and actor.visual.attack_clip=="Common_Melee_F","Guncannon follows with F "+kit)
 check_new_gear()
 check_dom_and_flight(world)
 world.queue_free()
 await process_frame
 print("UNIT LOADOUT failures=",failed)
 quit(failed)
