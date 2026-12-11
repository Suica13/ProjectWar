extends SceneTree
var checks=0
var failures=0
func check(ok,label):
 checks+=1
 if not ok:failures+=1;push_error(label)
func _initialize():call_deferred("run")
func run():
 var store=load("res://scripts/core/authored_catalog.gd")
 var builder=load("res://scripts/core/loadout_builder.gd")
 var visual=load("res://scripts/gm_visual.gd").new()
 var catalog=root.get_node("Catalog")
 for id in ["RGM_79_G_SP","MS_05S","MS_08TX"]:
  var doc=store.resolve(store.read(catalog.index[id].file))
  for v in doc.variants:
   var m=builder.build(v,{})
   if id=="MS_08TX":
    var state={"heldWeapon":"Common_Grenade_A","weaponDisplayIndex":2,"heldAttacking":true}
    check(not m.unit.layers.any(func(l):return "HeatSword" in str(l.name) and visual.layer_visible(l,state)),id+" "+v.id+" grenade does not show sword")
    state={"heldWeapon":"ZN_HeatSword_AF_A","weaponDisplayIndex":1,"heldAttacking":false}
    check(m.unit.layers.any(func(l):return "HeatSword" in str(l.name) and visual.layer_visible(l,state)),id+" sword remains visible when held")
   else:
    for index in m.main_slots+m.secondary_slots:
     var w=m.weapons[int(index)]
     if not "Sniper" in str(w.id):continue
     for attacking in [false,true]:
      var state={"heldWeapon":w.id,"weaponDisplayIndex":int(w.get("displayIndex",0)),"heldAttacking":attacking}
      check(m.unit.layers.any(func(l):return str(w.id) in str(l.name) and visual.layer_visible(l,state)),id+" "+v.id+" sniper visibility "+str(attacking))
 check(FileAccess.file_exists("res://assets/shared/equipment/ZN_380mmBazooka.png"),"380mm texture exists")
 check(not FileAccess.file_exists("res://assets/shared/equipment/ZN_360mmBazooka.png"),"old calibre asset renamed")
 visual.free();print("WEAPON VISIBILITY checks=",checks," failures=",failures);quit(1 if failures else 0)
