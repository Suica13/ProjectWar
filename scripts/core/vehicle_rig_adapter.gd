extends RefCounted
const Rig = preload("res://scripts/core/unit_rig.gd")
const Resources = preload("res://scripts/core/unit_resources.gd")
const TYPES = {"tank": "Vehicle_Tank", "ship": "Vehicle_Ship", "aircraft": "Vehicle_Aircraft"}

# Keep the shared tracked chassis rig even when the entire hull must aim.
static func fixed_gun(unit: Dictionary) -> bool:
 var controller: Dictionary = unit.get("vehicleController", {})
 if controller.get("type","") != "tank": return false
 for turret in controller.get("turrets",[]):
  if float(turret.get("arc",180)) > 0: return false
 return true

static func adapt_variant(variant: Dictionary, _template: Dictionary = {}) -> bool:
 var unit: Dictionary = variant.unit
 var kind = str(unit.get("vehicleController", {}).get("type", ""))
 if not TYPES.has(kind): return false
 var old: Dictionary = Resources.resolve(unit.skeleton)
 if old.values().any(func(b): return b.has("parent")): return false
 var path = "res://data/library/skeletons/" + TYPES[kind] + ".json"
 var template: Dictionary = Resources.resolve({"$resource": path})
 var skeleton = template.duplicate(true)
 for id in old:
  var parent = str(template.Body.parent) if id == "Body" else "Body"
  var local = Rig.relative(old[id], old.get(parent, {}))
  skeleton[id] = {"parent": parent, "x": local.x, "y": local.y}
  if not is_zero_approx(local.endDirOffset): skeleton[id].endDirOffset = local.endDirOffset
 unit.skeleton = {"$resource": path}
 var patch = Resources.difference(template, skeleton)
 if not patch.is_empty(): unit.skeleton.overrides = patch
 unit.rig = {"version": 2, "space": "parent-local", "animationSpace": "legacy-model"}
 return true
