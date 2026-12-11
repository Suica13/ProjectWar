extends RefCounted
## Keeps weapon/animation references intact; only rig and attachment fields are edited.
const Rig = preload("res://scripts/core/unit_rig.gd")
const Store = preload("res://scripts/core/authored_catalog.gd")
const Resources = preload("res://scripts/core/unit_resources.gd")
const RIG_ROOT = "res://data/library/skeletons"
var raw: Dictionary = {}
var variant_index := 0
var dirty := false

func load_unit(path: String) -> void:
 raw = JSON.parse_string(FileAccess.get_file_as_string(path))
 raw = Resources.expand_variants(raw)
 variant_index = 0
 dirty = false

func unit() -> Dictionary:
 return raw.variants[variant_index].unit

func resolved_unit() -> Dictionary:
 var wrapper = Resources.resolve({"unit": unit()})
 Resources.bind_visuals(wrapper)
 return wrapper.unit

func bones() -> Dictionary:
 return Resources.resolve(unit().skeleton)

func set_bones(value: Dictionary) -> void:
 var old: Dictionary = unit().skeleton
 if old.has("$resource"):
  unit().skeleton = {"$resource": old["$resource"]}
  var base = Resources.resolve(unit().skeleton)
  var overrides = Resources.difference(base, value)
  if not overrides.is_empty(): unit().skeleton.overrides = overrides
 else: unit().skeleton = value
 dirty = true

func add_bone(id: String, parent := "") -> String:
 if not Store.valid_id(id): return "节点 ID 只允许英文、数字、下划线、短横线"
 var value = bones()
 if value.has(id): return "节点 ID 已存在"
 if not parent.is_empty() and not value.has(parent): return "父节点不存在"
 value[id] = {"parent": parent, "x": 0, "y": 0}
 set_bones(value)
 return ""

func remove_bone(id: String) -> String:
 if resolved_unit().get("layers", []).any(func(layer): return layer.get("bone") == id):
  return "请先移除或改绑该节点下的贴图"
 var value = bones()
 if value.values().any(func(b): return Rig.parent_name(b) == id): return "请先移动或删除子骨骼"
 if value.size() <= 1: return "至少保留一个骨骼节点"
 value.erase(id)
 set_bones(value)
 return ""

func apply_rig(path: String) -> String:
 var rig = Resources.resolve({"$resource": path})
 if rig.is_empty(): return "骨骼模板为空或无法读取"
 var errors = Rig.validate(rig)
 if not errors.is_empty(): return "; ".join(errors)
 var missing: Array = []
 for layer in resolved_unit().get("layers", []):
  var bone = str(layer.get("bone", ""))
  if not rig.has(bone) and not bone in missing: missing.append(bone)
 if not missing.is_empty(): return "骨骼缺少贴图挂点：" + ", ".join(missing)
 unit().skeleton = {"$resource": path}
 dirty = true
 return ""

func save_rig(id: String) -> String:
 if not Store.valid_id(id): return "骨骼类型 ID 只允许英文、数字、下划线、短横线"
 var path = RIG_ROOT.path_join(id + ".json")
 if FileAccess.file_exists(path): return "该类型已存在，请用新的 ID 另存，避免影响其他单位"
 var error = write_json(path, bones())
 if error != OK: return "保存骨骼失败：" + error_string(error)
 Resources.cache.erase(path)
 unit().skeleton = {"$resource": path}
 dirty = true
 return ""

func set_layer(index: int, layer: Dictionary) -> void:
 var previous: Dictionary = resolved_unit().layers[index]
 var previous_name = str(previous.name)
 var changes = Resources.difference(previous, layer)
 changes.erase("$texturePath")
 var original: Dictionary = unit().layers[index]
 if original.has("$visual"):
  var baseline: Dictionary = Resources.resolve({"$resource": original["$visual"]}).layer
  var patch = Resources.difference(baseline, layer)
  unit().layers[index] = {"$visual": original["$visual"]}
  if not patch.is_empty(): unit().layers[index].overrides = patch
 else: unit().layers[index] = layer
 sync_loadout_layer(previous_name, unit().layers[index], changes)
 dirty = true

func bind_texture(bone: String, path: String) -> String:
 if not bones().has(bone): return "请先选择骨骼节点"
 if not path.begins_with("res://") or not ResourceLoader.exists(path, "Texture2D"):
  return "请选择项目内的有效贴图"
 var textures: Dictionary = unit().materials.textures
 var existing: Dictionary = resolved_unit().materials.textures
 var key = path.get_file()
 var n = 2
 while existing.has(key) and existing[key] != path:
  key = path.get_basename().get_file() + "_" + str(n) + "." + path.get_extension()
  n += 1
 textures[key] = path
 var used = resolved_unit().layers.map(func(layer): return str(layer.name))
 var name = bone + "_Texture"
 n = 2
 while name in used:
  name = bone + "_Texture_" + str(n)
  n += 1
 unit().layers.append({"name": name, "bone": bone, "texture": key, "order": 0, "scale": 1, "rotation": 0, "offset": {"x": 0, "y": 0}})
 sync_loadout_layer("", unit().layers[-1])
 dirty = true
 return ""

func clone_unit(id: String, label: String) -> String:
 if not Store.valid_id(id): return "单位 ID 只允许英文、数字、下划线、短横线"
 if FileAccess.file_exists(Store.ROOT + "/units/" + id + ".json") or FileAccess.file_exists("res://data/units/" + id + ".json"):
  return "单位 ID 已存在"
 raw = raw.duplicate(true)
 raw.id = id
 for variant in raw.variants:
  variant.unit.id = id
  variant.unit.name = label if not label.is_empty() else id
  variant.unit.code = id
 dirty = true
 return ""

func save_unit() -> String:
 var errors = Store.validate(Resources.resolve(raw))
 if not errors.is_empty(): return "保存校验失败：" + "; ".join(errors)
 var packed = raw.duplicate(true)
 for i in range(1, packed.variants.size()):
  var variant: Dictionary = packed.variants[i]
  packed.variants[i] = {"$variant": 0, "id": variant.id, "overrides": Resources.difference(packed.variants[0], variant)}
 var error = write_json(Store.ROOT + "/units/" + str(raw.id) + ".json", packed)
 if error != OK: return "保存失败：" + error_string(error)
 dirty = false
 return ""

static func write_json(path: String, data: Dictionary) -> Error:
 var absolute = ProjectSettings.globalize_path(path)
 var error = DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
 if error != OK: return error
 var file = FileAccess.open(path + ".tmp", FileAccess.WRITE)
 if file == null: return FileAccess.get_open_error()
 file.store_string(Resources.format_json(integer_numbers(data)) + "\n")
 file.close()
 if FileAccess.file_exists(path):
  error = DirAccess.copy_absolute(absolute, absolute + ".bak")
  if error != OK: return error
 return DirAccess.rename_absolute(absolute + ".tmp", absolute)

func sync_loadout_layer(previous_name: String, value: Dictionary, changes: Dictionary = {}) -> void:
 var variant: Dictionary = raw.variants[variant_index]
 if not variant.get("loadout", {}).has("layers"): return
 var collection: Array = variant.loadout.layers
 for i in range(collection.size()):
  if str(Resources.resolve(collection[i]).get("name", "")) == previous_name:
   # Equipment has its own ownership and visibility rules. Apply only the fields
   # actually edited, rather than replacing its layer with the unit default.
   var source: Dictionary = collection[i]
   var updated: Dictionary = Resources.apply_patch(Resources.resolve(source), changes)
   updated.erase("$texturePath")
   if source.has("$visual"):
    var baseline: Dictionary = Resources.resolve({"$resource": source["$visual"]}).layer
    collection[i] = {"$visual": source["$visual"]}
    var patch = Resources.difference(baseline, updated)
    if not patch.is_empty(): collection[i].overrides = patch
   else: collection[i] = updated
   return
 collection.append(value.duplicate(true))

func remove_layer(index: int) -> void:
 var name = str(resolved_unit().layers[index].name)
 unit().layers.remove_at(index)
 var variant: Dictionary = raw.variants[variant_index]
 if variant.get("loadout", {}).has("layers"):
  variant.loadout.layers = variant.loadout.layers.filter(func(layer): return str(Resources.resolve(layer).get("name", "")) != name)
 dirty = true

func reparent(id: String, parent: String) -> String:
 var skeleton = bones()
 var rest = Rig.worlds(skeleton)
 skeleton[id].parent = parent
 var errors = Rig.validate(skeleton)
 if not errors.is_empty(): return "; ".join(errors)
 var local = Rig.relative(rest[id], rest.get(parent, {}))
 skeleton[id] = {"parent": parent, "x": local.x, "y": local.y, "endDirOffset": local.endDirOffset}
 set_bones(skeleton)
 return ""

func preview_model() -> Dictionary:
 var data = Store.resolve(Resources.resolve(raw))
 preload("res://scripts/core/developer_weapon_rules.gd").prepare(data)
 var variant = preload("res://scripts/core/shared_armory.gd").apply(data.variants[variant_index])
 var model = preload("res://scripts/core/loadout_builder.gd").build(variant, {})
 model.animations = data.get("animations", {})
 return model

static func integer_numbers(value):
 if value is float and value == floor(value): return int(value)
 if value is Array: return value.map(integer_numbers)
 if value is Dictionary:
  var result: Dictionary = {}
  for key in value: result[key] = integer_numbers(value[key])
  return result
 return value
