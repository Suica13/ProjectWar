extends RefCounted
const Rig = preload("res://scripts/core/unit_rig.gd")
const Resources = preload("res://scripts/core/unit_resources.gd")
const REFERENCE = "res://data/library/skeletons/ProjectDuel_Humanoid.json"
const TEMPLATE = "res://data/library/skeletons/ProjectDuel_Humanoid.json"
# Wheeled/tracked MS retain their independent structure, even when their old
# source files contain unused human limb placeholders.
const SPECIAL_CHASSIS = ["MS_06V", "MS_12", "RMV_1", "RTX_440", "RX_75", "RX_75R", "YMT_05"]
const REQUIRED = ["Pelvis", "Body", "LeftArm", "RightArm", "LeftLeg", "RightLeg", "LeftFoot", "RightFoot"]
const MOUNTS = {"LeftArm": "ArmL_WeaponRoot", "RightArm": "ArmR_WeaponRoot", "Head": "Head_WeaponRoot", "Body": "Body_WeaponRoot", "Pelvis": "Crotch_WeaponRoot", "LeftShoulder": "ShoulderL_WeaponRoot", "RightShoulder": "ShoulderR_WeaponRoot", "LeftLeg": "LegL_WeaponRoot", "RightLeg": "LegR_WeaponRoot"}

static func eligible(unit: Dictionary) -> bool:
 if str(unit.get("id", "")) in SPECIAL_CHASSIS: return false
 if not "MS" in unit.get("unitTags", []): return false
 if str(unit.get("vehicleController", {}).get("type", "mech")) in ["tank", "ship", "aircraft"]: return false
 return REQUIRED.all(func(id): return unit.get("skeleton", {}).has(id))

static func convert_bones(old: Dictionary, template: Dictionary) -> Dictionary:
 var result = template.duplicate(true)
 # First place every original node at its own unchanged world bind transform.
 # Legacy animation tracks continue to target these same IDs.
 for id in old:
  var parent = Rig.parent_name(template.get(id, {}))
  var local = Rig.relative(old[id], old.get(parent, {}))
  result[id] = {"parent": parent, "x": local.x, "y": local.y}
  if not is_zero_approx(local.endDirOffset): result[id].endDirOffset = local.endDirOffset
 # The only original endpoints parented to newly-created nodes need a second
 # pass, since their parents did not exist in the source flat skeleton.
 var world = Rig.worlds(result)
 for id in old:
  var parent = Rig.parent_name(result[id])
  if not parent.is_empty() and not old.has(parent):
   var local = Rig.relative(old[id], world[parent])
   result[id] = {"parent": parent, "x": local.x, "y": local.y}
   if not is_zero_approx(local.endDirOffset): result[id].endDirOffset = local.endDirOffset
 return result

static func rebind(layer: Dictionary, skeleton: Dictionary) -> void:
 var bone = str(layer.get("bone", ""))
 if not MOUNTS.has(bone): return
 var target: String = MOUNTS[bone]
 if not skeleton.has(target): return
 var mount: Dictionary = skeleton[target]
 # Mounts have zero local rotation and unit scale in the Duel framework.
 var offset: Dictionary = layer.get("offset", {})
 layer.bone = target
 layer.offset = {"x": snappedf(float(offset.get("x", 0)) - float(mount.x), 0.001), "y": snappedf(float(offset.get("y", 0)) - float(mount.y), 0.001)}

static func adapt_variant(variant: Dictionary, template: Dictionary) -> bool:
 var unit: Dictionary = variant.unit
 var old: Dictionary = Resources.resolve(unit.skeleton)
 var resolved: Dictionary = unit.duplicate(true); resolved.skeleton = old
 if not eligible(resolved) or old.values().any(func(b): return b.has("parent")): return false
 var skeleton = convert_bones(old, template)
 var patch = Resources.difference(template, skeleton)
 unit.skeleton = {"$resource": TEMPLATE}
 if not patch.is_empty(): unit.skeleton.overrides = patch
 unit.rig = {"version": 2, "space": "parent-local", "animationSpace": "legacy-model"}
 # Edit unit and equipment collections independently: some units have different
 # loadout layers. Shared weapon files remain untouched.
 for collection in [unit.get("layers", []), variant.get("loadout", {}).get("layers", [])]:
  for i in range(collection.size()):
   var source: Dictionary = collection[i]
   var layer: Dictionary = Resources.resolve(source)
   layer.erase("$texturePath")
   if not source.has("$visual") and not str(layer.get("name", "")).begins_with("Shield") and layer.get("equipmentOwners", []).is_empty(): continue
   rebind(layer, skeleton)
   for pose in layer.get("weaponVisual", {}).values():
    if pose is Dictionary and pose.has("bone"): rebind(pose, skeleton)
   if source.has("$visual"):
    var base: Dictionary = Resources.resolve({"$resource": source["$visual"]}).layer
    var overrides = Resources.difference(base, layer)
    collection[i] = {"$visual": source["$visual"]}
    if not overrides.is_empty(): collection[i].overrides = overrides
   else: collection[i] = layer
 return true
