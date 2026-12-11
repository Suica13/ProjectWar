extends SceneTree
const Doc = preload("res://scripts/developer/skeleton_document.gd")
func _initialize(): call_deferred("run")
func run():
 var doc = Doc.new(); doc.load_unit("res://data/units/RGM_79.json")
 var old = Doc.new(); old.load_unit("res://artifacts/RGM_79-before-duel-rig.json")
 DirAccess.copy_absolute(ProjectSettings.globalize_path("res://data/units/RGM_79.json"), ProjectSettings.globalize_path("res://artifacts/RGM_79-before-equipment-fix.json"))
 for i in range(doc.raw.variants.size()):
  doc.variant_index = i; old.variant_index = i
  var bones = doc.bones(); var world = Doc.Rig.worlds(bones)
  for id in ["LeftWeapon", "RightWeapon"]:
   var parent = str(bones[id].parent)
   var local = Doc.Rig.relative(old.bones()[id], world[parent])
   bones[id] = {"parent":parent,"x":local.x,"y":local.y}
  doc.set_bones(bones)
  var current: Dictionary = {}
  for layer in doc.raw.variants[i].loadout.layers:
   var resolved: Dictionary = Doc.Resources.resolve(layer)
   current[resolved.name] = resolved
  var restored: Array = []
  for source in old.raw.variants[i].loadout.layers:
   var layer: Dictionary = Doc.Resources.resolve(source)
   var edited: Dictionary = current.get(layer.name, {})
   for field in ["bone", "offset", "rotation", "scale", "order", "texture"]:
    if edited.has(field): layer[field] = edited[field]
    else: layer.erase(field)
   layer.erase("$texturePath")
   if source.has("$visual"):
    var packed = {"$visual":source["$visual"]}
    var baseline: Dictionary = Doc.Resources.resolve({"$resource":source["$visual"]}).layer
    var patch = Doc.Resources.difference(baseline,layer)
    if not patch.is_empty(): packed.overrides = patch
    restored.append(packed)
   else: restored.append(layer)
  doc.raw.variants[i].loadout.layers = restored
 var data = doc.raw.duplicate(true)
 for i in range(1, data.variants.size()):
  data.variants[i] = {"$variant":0,"id":data.variants[i].id,"overrides":Doc.Resources.difference(data.variants[0],data.variants[i])}
 assert(Doc.Store.validate(Doc.Resources.resolve(data)).is_empty())
 Doc.write_json("res://artifacts/RGM_79-repaired.json",data)
 var error = DirAccess.copy_absolute(ProjectSettings.globalize_path("res://artifacts/RGM_79-repaired.json"),ProjectSettings.globalize_path("res://data/units/RGM_79.json"))
 print("RGM equipment repaired: ",data.variants.size()," variants; error=",error)
 quit(error)
