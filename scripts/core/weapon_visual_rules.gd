extends RefCounted
# Unit-owned art stays independent of shared weapon damage/skill definitions.
static func mode(layer:Dictionary)->String:return str(layer.get("weaponVisual",{}).get("mode","inherit"))
static func held(rule:Dictionary,weapon_id:String)->bool:return weapon_id in rule.get("weapons",[])
static func visible(layer:Dictionary,weapon_id:String)->bool:
 var rule:Dictionary=layer.get("weaponVisual",{})
 match str(rule.get("mode","inherit")):
  "hidden":return false
  "held":return held(rule,weapon_id)
  "holstered":return not held(rule,weapon_id)
 return true
static func resolve(layer:Dictionary,weapon_id:String)->Dictionary:
 var rule:Dictionary=layer.get("weaponVisual",{})
 if str(rule.get("mode","inherit"))!="mount":return layer
 var pose:Dictionary=rule.get("held" if held(rule,weapon_id) else "holstered",{})
 var result=layer.duplicate()
 for key in ["bone","offset","rotation","scale","order","texture"]:
  if pose.has(key):result[key]=pose[key]
 return result
static func apply_animations(model:Dictionary):
 _apply_unit_overrides(model)
 preload("res://scripts/core/melee_library.gd").bind(model)

static func _apply_unit_overrides(model:Dictionary):
 var bindings:Dictionary=model.unit.get("weaponAnimationOverrides",{})
 if bindings.is_empty():return
 model.weapons=model.weapons.duplicate(true)
 for weapon in model.weapons:
  var overrides:Dictionary=bindings.get(str(weapon.id),{})
  for key in ["clip","reloadClip","combos"]:
   if overrides.has(key):weapon[key]=overrides[key]
