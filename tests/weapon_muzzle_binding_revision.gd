extends SceneTree
var checks=0
var failures=0
var tips={}
var barrels=0
var models=0
func check(value,label):
 checks+=1
 if not value:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func audit_mounts(visual,model,label):
 models+=1
 visual.model=model
 visual.rotation=0
 visual.weapon_slot=model.main_slots[0] if model.main_slots.size() else 0
 visual.build_model()
 for slot in model.main_slots+model.secondary_slots:
  if slot<0 or slot>=model.weapons.size():continue
  var w=model.weapons[slot]
  if w.get("type")=="melee" and not w.get("projectile",{}).has("tether"):continue
  var muzzle=w.get("muzzle",{})
  var mounts=muzzle.get("mounts",[muzzle])
  for i in mounts.size():
   var m=mounts[i]
   barrels+=1
   var bound=visual.muzzle_layer(w,m)
   var tag=label+" "+w.id+" #"+str(i)
   if bound.is_empty():
    check(visual.rig_rest.has(m.get("bone","Body")),tag+" has a rig mount")
    continue
   check(visual.sprites.has(bound),tag+" resolves "+bound)
   if not visual.sprites.has(bound):continue
   var sprite=visual.sprites[bound]
   var tex=sprite.texture.resource_path.get_file()
   if not tips.has(tex):continue
   var tip=Vector2(tips[tex][0],tips[tex][1])
   # The frame launcher uses independent ports on one shared texture.
   if w.id=="EF_RX_80_PR_2_FrameLauncher_MS":tip=Vector2(3,-14)
   if w.id=="EF_RX_80_PR_2_FrameLauncher_MG":tip=Vector2(-2,-16)
   if w.id=="EF_RGM_79DO_BR":tip.x=-0.5 if i==0 else 0.5
   # The shorter barrel on the new right forearm ends a pixel behind its twin.
   if tex=="EF_FA_78_1_BR.png" and model.unit.id in ["FA_78_1","FA_78_1_NA"]:
    tip=Vector2(-2.5,-15) if i==0 else Vector2(0,-16)
   visual.weapon_slot=slot
   visual.attack_clip=w.clip if w.get("clip") is String else ""
   visual.attack_time=0.08
   var origin=visual.muzzle_position(slot,i)
   check(origin.distance_to(sprite.to_global(tip))<0.01,tag+" reaches "+tex)
   if w.get("calibratedMuzzle",false):
    check(w.get("flashAdvance",0)==0,tag+" calibrated flash has no extra offset")

func run():
 tips=JSON.parse_string(FileAccess.get_file_as_string("res://tools/t2-muzzle-points.json"))
 check(tips.size()>50,"reference barrel coordinates loaded")
 var catalog=root.get_node("Catalog")
 var visual=load("res://scripts/gm_visual.gd").new()
 visual.model=catalog.model({"unit":"RX_79_G","kit":"machine_gun"})
 root.add_child(visual)
 var covered=0
 for entry in catalog.entries:
  for kit in entry.kits:
   var model=catalog.model({"unit":entry.id,"kit":kit.id})
   var label=entry.id+"/"+kit.id
   audit_mounts(visual,model,label)
   for a in model.unit.get("abilities",[]):
    var alt={}
    if a.type in ["armor_purge","ejection"]:
     alt=catalog.model({"unit":entry.id,"kit":kit.id,"authored_form":a.id})
    elif a.type in ["flight","transform"]:
     alt=catalog.model({"unit":entry.id,"kit":kit.id,"transformed":true})
    elif a.has("form"):
     alt=preload("res://scripts/core/unit_form.gd").apply(model,a.form)
    if not alt.is_empty():audit_mounts(visual,alt,label+"/"+a.id)
   for index in model.main_slots:
    var weapon=model.weapons[index]
    if not str(weapon.id).begins_with("EF_100mmMG"):continue
    visual.model=model;visual.weapon_slot=index;visual.build_model()
    var original=weapon.muzzle.duplicate(true)
    var muzzle=weapon.muzzle.mounts[0] if weapon.muzzle.has("mounts") else weapon.muzzle
    var bound=visual.muzzle_layer(weapon,muzzle)
    check(visual.sprites.has(bound),str(entry.id)+" muzzle has equipped sprite")
    if not visual.sprites.has(bound):continue
    for angle in [0.0,PI/2,PI]:
     visual.rotation=angle;visual.attack_clip=str(weapon.get("clip",""));visual.attack_time=0.15
     var actual=visual.muzzle_position(index)
     var point=muzzle.point
     var expected=visual.sprites[bound].to_global(Vector2(point.x,point.y))
     check(actual.is_equal_approx(expected),str(entry.id)+" muzzle follows animated weapon")
    check(weapon.muzzle==original,"unit does not rewrite shared muzzle")
    covered+=1
 # The Zudah kits have two names for the held gun and no plain ZN_120mmMG
 # sprite. Check the barrel itself, not the (possibly stale) declared point.
 for id in ["EMS_10","EMS_10_1"]:
  var model=catalog.model({"unit":id,"kit":"kit_0"})
  var gun="ZN_120mmMG_Common_Shoot_A"
  var slot=model.weapons.find_custom(func(w):return w.id==gun)
  check(slot in model.main_slots,id+" single-hand MG equipped")
  if slot not in model.main_slots:continue
  visual.model=model;visual.weapon_slot=slot;visual.build_model()
  check(visual.sprites.has(gun),id+" held MG sprite")
  if not visual.sprites.has(gun):continue
  for angle in [0.0,PI/2,PI,-PI/4]:
   visual.rotation=angle;visual.attack_clip=model.weapons[slot].clip;visual.attack_time=0.1
   var muzzle=visual.muzzle_position(slot)
   var sprite=visual.sprites[gun]
   # The first two opaque muzzle pixels span x=8..9 at y=11.
   var tip=sprite.get_rect().position+Vector2(9,11)
   check(muzzle.is_equal_approx(sprite.to_global(tip)),id+" muzzle follows 120mm barrel at "+str(angle))
  covered+=1
 # Keep the back-mounted cannon above the shoulder plate without rotating with the arm.
 visual.model=catalog.model({"unit":"FA_78_1","kit":"standard"})
 var cannon_slot=visual.model.weapons.find_custom(func(w):return w.id=="Common_Cannon")
 visual.weapon_slot=cannon_slot
 visual.build_model()
 var cannon=visual.sprites.FA_78_1_Cannon
 check(visual.layer_specs.FA_78_1_Cannon.bone=="Body","FA-78-1 cannon follows the torso")
 check(visual.sprites.ShoulderR.z_index<cannon.z_index and cannon.z_index<visual.sprites.Head.z_index,"FA-78-1 shoulder, cannon, head draw order")
 for angle in [0.0,PI/4,PI/2,PI]:
  visual.rotation=angle
  visual.attack_clip="Common_Cannon_Shoot_A"
  visual.attack_time=0.25
  var origin=visual.muzzle_position(cannon_slot)
  check(cannon.scale.is_equal_approx(Vector2.ONE) and is_zero_approx(cannon.skew),"FA-78-1 cannon keeps its pixel aspect")
  check(origin.is_equal_approx(cannon.to_global(Vector2(0,-13.5))),"FA-78-1 cannon muzzle follows the tip")
 covered+=1
 # A deliberate unit override still has priority and uses the supplied point.
 visual.model=catalog.model({"unit":"RX_79_G","kit":"machine_gun"})
 var index=visual.model.main_slots.filter(func(i):return visual.model.weapons[i].id=="EF_100mmMG")[0]
 visual.model.weapons[index].muzzle={"layer":"EF_100mmMG_EF_100mmMG","point":{"x":3,"y":-19}}
 visual.weapon_slot=index;visual.build_model()
 check(visual.muzzle_position(index).is_equal_approx(visual.sprites.EF_100mmMG_EF_100mmMG.to_global(Vector2(3,-19))),"explicit muzzle override respected")
 visual.free()
 print("WEAPON MUZZLE models=",models," barrels=",barrels," multi-angle=",covered," checks=",checks," failures=",failures)
 quit(1 if failures else 0)
