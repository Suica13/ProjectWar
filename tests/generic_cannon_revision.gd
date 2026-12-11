extends SceneTree
var checks=0
var failures=0
func check(ok,label):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
 var store=load("res://scripts/core/authored_catalog.gd")
 var mounts=load("res://scripts/core/unit_weapon_mounts.gd")
 var builder=load("res://scripts/core/loadout_builder.gd")
 var doc=store.resolve(store.read("res://data/units/MS_06K.json"))
 var base=builder.build(doc.variants[0],{})
 for id in mounts.GENERIC_CANNONS:
  var w=store.read("res://data/library/weapons/"+id+"/weapon.json")
  check(not w.has("muzzle") and not w.has("editorVisuals"),id+" has no unit artwork or muzzle")
  check(w.level==(2 if "Lv2" in id else 1),id+" level")
  check((w.stopToFireDuration==0)==("NoStop" in id),id+" movement behavior")
  var unit=base.unit.duplicate(true)
  unit.weaponMounts[w.unitMount]={"muzzle":{"layer":"MS_06K_Cannon","point":{"x":-0.5,"y":0}}}
  var model=mounts.apply({"unit":unit,"weapons":[w]})
  check(not model.weapons[0].disabled and model.weapons[0].muzzle.layer=="MS_06K_Cannon",id+" uses unit mount")
 var variant=doc.variants[0].duplicate(true)
 variant.main_slots=variant.main_slots.filter(func(i):return variant.weapons[int(i)].id!="Common_Cannon_NoStop")
 var model=builder.build(variant,{})
 var cannon=model.unit.layers.filter(func(l):return l.name=="MS_06K_Cannon")
 check(cannon.size()==1 and cannon[0].bodyMounted and not cannon[0].get("hidden",false),"body cannon persists without weapon selected")
 var visual=load("res://scripts/gm_visual.gd").new()
 check(visual.layer_visible(cannon[0],{"heldWeapon":"other","weaponDisplayIndex":99}),"body cannon remains visible with other weapon held")
 visual.free()
 var resources=load("res://scripts/core/unit_resources.gd")
 var own_layer=cannon[0].duplicate(true)
 var saved={"unit":{"layers":[own_layer],"materials":{"textures":{own_layer.texture:model.unit.materials.textures[own_layer.texture]}}},"weapons":model.weapons}
 resources.prepare_visuals(saved)
 check(not saved.unit.layers[0].has("$visual") and saved.unit.materials.textures.has(own_layer.texture),"saving retains cannon artwork on unit")
 var w=store.read("res://data/library/weapons/Common_Cannon/weapon.json")
 check(mounts.apply({"unit":{"layers":[]},"weapons":[w]}).weapons[0].disabled,"unbound cannon cannot fire from guessed position")
 for id in mounts.GENERIC_DOUBLE_CANNONS:
  var double=store.read("res://data/library/weapons/"+id+"/weapon.json")
  check(not double.has("muzzle") and double.unitMount=="shoulder_cannon_pair","double cannon uses unit pair binding")
 for id in ["RX_77_2","RX_77_3","RX_77_3D"]:
  var twin_doc=store.resolve(store.read("res://data/units/"+id+".json"))
  var v=twin_doc.variants[0].duplicate(true)
  for key in ["main_slots","secondary_slots"]:
   v[key]=v[key].filter(func(i):return not str(v.weapons[int(i)].id).begins_with("Common_DoubleCannon") and not v.weapons[int(i)].has("mortar"))
  var twin=builder.build(v,{})
  var body=twin.unit.layers.filter(func(l):return l.name==id+"_Cannon")
  check(body.size()==1 and body[0].bodyMounted and not body[0].get("hidden",false),id+" keeps body cannons without weapon slots")
  for weapon in twin.weapons:
   if weapon.get("unitMount")=="shoulder_cannon_pair":check(weapon.muzzle.mounts.size()==2 and not weapon.disabled,id+" preserves two muzzle positions")
 print("GENERIC CANNON checks=",checks," failures=",failures)
 quit(1 if failures else 0)
