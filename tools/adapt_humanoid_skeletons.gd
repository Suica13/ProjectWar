extends SceneTree
const Doc = preload("res://scripts/developer/skeleton_document.gd")
const Adapter = preload("res://scripts/core/humanoid_rig_adapter.gd")
const Rig = preload("res://scripts/core/unit_rig.gd")
const BACKUP = "res://artifacts/humanoid-rig-backup"
const STAGE = "res://artifacts/humanoid-rig-staged"
var failures: Array = []
var rest_checks := 0
var layer_checks := 0
func _initialize(): call_deferred("run")
func check(ok: bool, text: String):
 if not ok: failures.append(text); push_error(text)
func layer_transform(layer: Dictionary, rest: Dictionary) -> Transform2D:
 var bone: Dictionary = rest.get(str(layer.get("bone", "")), {})
 var angle = deg_to_rad(Rig.angle(bone))
 var offset: Dictionary = layer.get("offset", {})
 var position = Vector2(float(bone.get("y", 0)), float(bone.get("x", 0))) + Vector2(float(offset.get("y", 0)), float(offset.get("x", 0))).rotated(angle)
 return Transform2D(angle + deg_to_rad(float(layer.get("rotation", 0))), position)
func verify_variant(before: Dictionary, after: Dictionary, label: String):
 var old: Dictionary = Doc.Resources.resolve(before.unit.skeleton)
 var skeleton: Dictionary = Doc.Resources.resolve(after.unit.skeleton)
 var rest = Rig.worlds(skeleton)
 check(Rig.validate(skeleton).is_empty(), label + " valid hierarchy")
 for id in old:
  rest_checks += 1
  check(Vector2(float(rest[id].x)-float(old[id].get("x",0)),float(rest[id].y)-float(old[id].get("y",0))).length()<0.003 and absf(Rig.angle(rest[id])-Rig.angle(old[id]))<0.003,label+" rest bone "+str(id))
 for fields in [[before.unit.get("layers", []), after.unit.get("layers", [])], [before.get("loadout", {}).get("layers", []), after.get("loadout", {}).get("layers", [])]]:
  check(fields[0].size()==fields[1].size(),label+" layer count")
  for i in range(fields[0].size()):
   var a: Dictionary = Doc.Resources.resolve(fields[0][i]); var b: Dictionary = Doc.Resources.resolve(fields[1][i])
   var clean_a = a.duplicate(true);var clean_b = b.duplicate(true)
   for layer in [clean_a,clean_b]:
    layer.erase("bone");layer.erase("offset")
    for state in layer.get("weaponVisual",{}).values():
     if state is Dictionary:state.erase("bone");state.erase("offset")
   check(clean_a==clean_b,label+" visibility and non-transform layer fields unchanged")
   for state in ["base", "held", "holstered"]:
    var la = a if state == "base" else Doc.Store.merge(a,a.get("weaponVisual",{}).get(state,{}))
    var lb = b if state == "base" else Doc.Store.merge(b,b.get("weaponVisual",{}).get(state,{}))
    var ta = layer_transform(la,old); var tb = layer_transform(lb,rest)
    layer_checks += 1
    check(ta.origin.distance_to(tb.origin)<0.003 and absf(ta.get_rotation()-tb.get_rotation())<0.0001,label+" layer "+str(a.get("name",i))+" "+state)
 # Other data must survive byte-for-byte structurally, including weapon configs.
 var a = before.duplicate(true); var b = after.duplicate(true)
 for value in [a,b]:
  value.unit.erase("skeleton");value.unit.erase("rig");value.unit.erase("layers")
  if value.has("loadout"): value.loadout.erase("layers")
 check(a==b,label+" non-rig data unchanged")
func run():
 var reference: Dictionary = Doc.Resources.resolve({"$resource": Adapter.REFERENCE})
 var base = Doc.new(); base.load_unit("res://data/units/MS_06F.json")
 var common: Dictionary
 if FileAccess.file_exists(Adapter.TEMPLATE): common=Doc.Resources.resolve({"$resource":Adapter.TEMPLATE})
 else:
  var source = base.bones(); var standard: Dictionary = {}
  for id in reference:
   if source.has(id): standard[id]=source[id]
  common = Adapter.convert_bones(standard,reference)
  check(Doc.write_json(Adapter.TEMPLATE,common)==OK,"write shared humanoid rig")
 var report: Dictionary = {"units":[],"skipped":[],"restChecks":0,"layerChecks":0}
 var prepared: Array = []
 for path in Doc.Store.files("res://data/units") + Doc.Store.files(Doc.Store.ROOT+"/units"):
  var doc = Doc.new();doc.load_unit(path)
  var before = doc.raw.duplicate(true)
  var changed := false
  var variants := 0
  for i in range(doc.raw.variants.size()):
   if Adapter.adapt_variant(doc.raw.variants[i],common):
    changed=true;variants+=1
    verify_variant(before.variants[i],doc.raw.variants[i],str(doc.raw.id)+"/"+str(i))
  if not changed:report.skipped.append(str(doc.raw.id));continue
  var data = doc.raw.duplicate(true)
  for i in range(1,data.variants.size()):
   var variant: Dictionary = data.variants[i]
   data.variants[i]={"$variant":0,"id":variant.id,"overrides":Doc.Resources.difference(data.variants[0],variant)}
  check(Doc.Resources.resolve(data)==Doc.Resources.resolve(doc.raw),str(doc.raw.id)+" packed roundtrip exact")
  check(Doc.Store.validate(Doc.Resources.resolve(data)).is_empty(),str(doc.raw.id)+" saved unit validates")
  var relative = path.trim_prefix("res://")
  var backup_path = BACKUP.path_join(relative)
  var staged_path = STAGE.path_join(relative)
  DirAccess.make_dir_recursive_absolute(ProjectSettings.globalize_path(backup_path.get_base_dir()))
  if not FileAccess.file_exists(backup_path):
   check(DirAccess.copy_absolute(ProjectSettings.globalize_path(path),ProjectSettings.globalize_path(backup_path))==OK,str(doc.raw.id)+" backup")
  check(Doc.write_json(staged_path,data)==OK,str(doc.raw.id)+" stage")
  prepared.append({"path":path,"staged":staged_path,"sha256":FileAccess.get_sha256(path)})
  report.units.append({"id":doc.raw.id,"variants":variants,"backup":backup_path})
 report.restChecks=rest_checks;report.layerChecks=layer_checks;report.failures=failures
 Doc.write_json("res://artifacts/humanoid-rig-report.json",report)
 print("PREPARED %d units; %d rest nodes; %d layer transforms; %d failures"%[prepared.size(),rest_checks,layer_checks,failures.size()])
 if not failures.is_empty():quit(1);return
 if "--apply" in OS.get_cmdline_user_args():
  for entry in prepared:check(FileAccess.get_sha256(entry.path)==entry.sha256,"source unchanged: "+str(entry.path))
  if not failures.is_empty():quit(1);return
  for entry in prepared:
   var error = DirAccess.copy_absolute(ProjectSettings.globalize_path(entry.staged),ProjectSettings.globalize_path(entry.path))
   if error!=OK:push_error("Write failed: "+str(entry.path));quit(1);return
  print("APPLIED %d individually validated units; originals retained in %s"%[prepared.size(),BACKUP])
 quit()
