extends SceneTree
var checks=0
var failures=0
func check(value,label):
 checks+=1
 if not value:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
 var catalog=root.get_node("Catalog")
 var visual=load("res://scripts/gm_visual.gd").new()
 visual.model=catalog.model({"unit":"RX_79_G","kit":"machine_gun"})
 root.add_child(visual)
 var covered=0
 for entry in catalog.entries:
  for kit in entry.kits:
   var model=catalog.model({"unit":entry.id,"kit":kit.id})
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
 # A deliberate unit override still has priority and uses the supplied point.
 visual.model=catalog.model({"unit":"RX_79_G","kit":"machine_gun"})
 var index=visual.model.main_slots.filter(func(i):return visual.model.weapons[i].id=="EF_100mmMG")[0]
 visual.model.weapons[index].muzzle={"layer":"EF_100mmMG_EF_100mmMG","point":{"x":3,"y":-19}}
 visual.weapon_slot=index;visual.build_model()
 check(visual.muzzle_position(index).is_equal_approx(visual.sprites.EF_100mmMG_EF_100mmMG.to_global(Vector2(3,-19))),"explicit muzzle override respected")
 visual.free()
 print("WEAPON MUZZLE configs=",covered," checks=",checks," failures=",failures)
 quit(1 if failures else 0)
