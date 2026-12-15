extends SceneTree
const Doc = preload("res://scripts/developer/skeleton_document.gd")
const TEMPLATE = "res://data/library/skeletons/ProjectDuel_Humanoid.json"
const UNIT = "res://data/units/RGM_79.json"
const BACKUP = "res://artifacts/RGM_79-before-duel-rig.json"
func _initialize(): call_deferred("run")
func run():
 if not FileAccess.file_exists(BACKUP):
  var error = DirAccess.copy_absolute(ProjectSettings.globalize_path(UNIT), ProjectSettings.globalize_path(BACKUP))
  if error != OK: push_error("Backup failed"); quit(1); return
 var doc = Doc.new(); doc.load_unit(UNIT)
 var bindings: Dictionary = JSON.parse_string(FileAccess.get_file_as_string("res://artifacts/duel-rgm79-bindings.json"))
 for i in range(doc.raw.variants.size()):
  doc.variant_index = i
  doc.unit().skeleton = {"$resource": TEMPLATE, "overrides": Doc.Resources.difference(Doc.Resources.resolve({"$resource": TEMPLATE}), JSON.parse_string(FileAccess.get_file_as_string("res://artifacts/duel-reference-rig.json")))}
  doc.unit().rig = {"version": 2, "space": "parent-local", "animationSpace": "legacy-model"}
  var bones = doc.bones()
  var shared = Doc.Resources.resolve({"$resource": TEMPLATE})
  for limb in ["LeftLeg", "RightLeg", "LeftFoot", "RightFoot", "LeftArm", "RightArm", "LeftShoulder", "RightShoulder"]: bones[limb] = shared[limb].duplicate(true)
  var world = Doc.Rig.worlds(bones)
  for endpoint in ["LeftWeapon", "RightWeapon"]:
   var parent = str(bones[endpoint].parent)
   var local = Doc.Rig.relative({"x":0,"y":0}, world[parent])
   bones[endpoint] = {"parent":parent,"x":local.x,"y":local.y}
  doc.set_bones(bones)
  var layers: Array = doc.resolved_unit().layers
  for j in range(layers.size()):
   var layer: Dictionary = layers[j]
   var key = str(layer.get("texture", "")).get_basename() + "|" + str(layer.bone)
   var equipment = doc.unit().layers[j].has("$visual") or str(layer.get("name", "")) == "Shield"
   if equipment:
    rebind_mount(layer)
    for pose in layer.get("weaponVisual", {}).values():
     if pose is Dictionary and pose.has("bone"): rebind_mount(pose)
    doc.set_layer(j, layer)
   if bindings.has(key):
    # The mod sprites share a centered arm and shoulder pivot in legacy clips.
    var offset: Dictionary = bindings[key].offset
    if layer.bone in ["LeftArm", "RightArm", "LeftShoulder", "RightShoulder"]: offset = {"x":0,"y":0}
    if float(offset.x) == 0 and float(offset.y) == 0: layer.erase("offset")
    else: layer.offset = offset
    layer.order = bindings[key].order
    layer.erase("rotation")
    doc.set_layer(j, layer)
 var data = doc.raw.duplicate(true)
 for i in range(1, data.variants.size()):
  var variant: Dictionary = data.variants[i]
  data.variants[i] = {"$variant": 0, "id": variant.id, "overrides": Doc.Resources.difference(data.variants[0], variant)}
 var errors = Doc.Store.validate(Doc.Resources.resolve(data))
 if not errors.is_empty(): push_error(str(errors)); quit(1); return
 var error = Doc.write_json(UNIT, data)
 if error != OK: push_error(error_string(error)); quit(1); return
 print("RGM_79 adapted: %d configurations; original backed up in artifacts" % data.variants.size())
 quit()

func rebind_mount(layer: Dictionary) -> void:
 var mounts = {"LeftArm": "ArmL_WeaponRoot", "RightArm": "ArmR_WeaponRoot", "Head": "Head_WeaponRoot", "Body": "Body_WeaponRoot", "Pelvis": "Crotch_WeaponRoot"}
 var bone = str(layer.get("bone", ""))
 if not mounts.has(bone): return
 var skeleton: Dictionary = Doc.Resources.resolve({"$resource": TEMPLATE})
 var mount: Dictionary = skeleton[mounts[bone]]
 var offset: Dictionary = layer.get("offset", {})
 layer.bone = mounts[bone]
 layer.offset = {"x": snappedf(float(offset.get("x", 0)) - float(mount.x), 0.001), "y": snappedf(float(offset.get("y", 0)) - float(mount.y), 0.001)}
