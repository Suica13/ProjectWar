extends RefCounted
# Authored overrides are independent from the imported MOD source.
const ROOT := "res://data/authored"
const WEAPON_SLOT_LIMIT := 5
static func merge(base:Dictionary, patch:Dictionary)->Dictionary:
 var result=base.duplicate(true)
 for key in patch:
  if key in ["delivery","warhead"] and patch[key] is Dictionary and patch[key].has("kind") and result.get(key) is Dictionary and patch[key].kind!=result[key].get("kind",""):
   result[key]=patch[key].duplicate(true)
   continue
  result[key]=merge(result[key],patch[key]) if result.get(key) is Dictionary and patch[key] is Dictionary else duplicate_value(patch[key])
 return result
static func duplicate_value(value):return value.duplicate(true) if value is Dictionary or value is Array else value
static func valid_id(id:String)->bool:
 if id.is_empty():return false
 for c in id:
  if not c.to_lower() in "abcdefghijklmnopqrstuvwxyz0123456789_-":return false
 return true
static func read(path:String)->Dictionary:
 if not FileAccess.file_exists(path):return {}
 var parsed=JSON.parse_string(FileAccess.get_file_as_string(path))
 return preload("res://scripts/core/unit_resources.gd").resolve(parsed) if parsed is Dictionary else {}
static func files(folder:String)->Array:
 var result:Array=[]
 if not DirAccess.dir_exists_absolute(folder):return result
 for file in DirAccess.get_files_at(folder):
  if file.ends_with(".json"):result.append(folder.path_join(file))
 result.sort();return result
static func resolve(value, stack:Array=[]):
 if value is Array:return value.map(func(item):return resolve(item,stack))
 if not value is Dictionary:return value
 if value.has("$ref"):
  var ref:String=str(value["$ref"])
  var parts=ref.split("/")
  if parts.size()!=2 or not parts[0] in ["weapons","shields","skills"] or not valid_id(parts[1]) or ref in stack:return {}
  var chain=stack.duplicate();chain.append(ref)
  return merge(resolve(read(ROOT+"/library/"+ref+".json"),chain),resolve(value.get("overrides",{}),chain))
 var result:Dictionary={}
 for key in value:result[key]=resolve(value[key],stack)
 return result
static func entry(data:Dictionary,path:String)->Dictionary:
 var variant:Dictionary=preload("res://scripts/core/default_kit.gd").select(data);var unit:Dictionary=variant.unit
 var kits:Array=[]
 for v in data.variants:
  if str(v.id).begins_with("__preset_ai"):continue
  # Keep only the fields used by hangar cards. Building rigs and resolving
  # armament for the entire roster on a menu click stalls the main thread.
  kits.append({"id":v.id,"name":v.get("name",v.id),"cost":int(v.unit.stats.cost)+int(v.get("cost",0)),
   "card":{"name":v.unit.get("name",data.id),"tags":v.unit.get("tags",[]),"combatRole":v.unit.get("combatRole","normal"),
    "stats":{"adaptability":v.unit.stats.get("adaptability",{})}}})
 kits.sort_custom(func(a,b):return str(a.id)==str(variant.id) and str(b.id)!=str(variant.id))
 return {"id":data.id,"name":unit.get("name",data.id),"file":path,"icon":unit.materials.get("icon","res://icon.svg"),"tags":unit.get("tags",[]),"unit_tags":unit.get("unitTags",[]),"cost":int(unit.stats.cost)+int(variant.get("cost",0)),"kits":kits,"defaultKit":str(variant.id),"purchasePrice":int(data.get("purchasePrice",0)),"purchaseMaterials":int(data.get("purchaseMaterials",0)),"role":unit.get("combatRole","general"),"wip":unit.get("wip",false),"vehicle":unit.get("vehicleController",{}).get("type","mech"),"authored":true}
static func register(catalog)->void:
 for path in files(ROOT+"/units"):
  var data=resolve(read(path))
  if not data.get("variants") is Array or data.variants.is_empty():continue
  if not validate(data).is_empty():push_warning("Skipping invalid authored unit: "+path);continue
  var item=entry(data,path)
  var price:Dictionary=catalog.production_prices.get(item.id,{})
  for field in ["purchasePrice","purchaseMaterials"]:
   if not data.has(field) and price.has(field):item[field]=price[field]
  catalog.entries=catalog.entries.filter(func(old):return old.id!=item.id)
  catalog.index.erase(item.id)
  if item.wip and not OS.has_feature("editor"):continue
  catalog.entries.append(item);catalog.index[item.id]=item
  if not item.wip: catalog.pending_definitions[item.id]=data
static func validate(data:Dictionary)->Array[String]:
 var errors:Array[String]=[]
 if not valid_id(str(data.get("id",""))):errors.append("ID 只能使用英文、数字、下划线、短横线")
 check_refs(data,errors,[])
 var resolved:Dictionary=resolve(data)
 if not resolved.get("variants") is Array or resolved.variants.is_empty():errors.append("至少需要一个单位配置");return errors
 if resolved.has("defaultKit") and not resolved.variants.any(func(v):return str(v.get("id",""))==str(resolved.defaultKit)):errors.append("默认套件不存在")
 var ids:Dictionary={}
 for v in resolved.variants:
  if not v is Dictionary or not v.get("unit") is Dictionary:errors.append("配置缺少单位定义");continue
  for required in ["skeleton","materials","stats"]:
   if not v.unit.get(required) is Dictionary:errors.append("单位缺少对象: "+required)
  if v.unit.has("combatRole") and not v.unit.combatRole in ["raid","general","support","normal"]:errors.append("单位属性无效")
  if v.unit.get("skeleton") is Dictionary: errors.append_array(preload("res://scripts/core/unit_rig.gd").validate(v.unit.skeleton))
  for required in ["skills","main_slots","secondary_slots"]:
   if not v.get(required) is Array:errors.append("配置缺少列表: "+required)
  if not v.unit.get("stats",{}).has("hp") or float(v.unit.get("stats",{}).get("hp",0))<=0:errors.append("单位耐久必须大于零")
  if ids.has(v.get("id")):errors.append("配置 ID 重复: "+str(v.get("id")))
  ids[v.get("id")]=true
  if not v.get("weapons") is Array or v.weapons.is_empty():errors.append("配置至少需要一把武器");continue
  for key in ["main_slots","secondary_slots"]:
   if not v.get(key,[]) is Array:continue
   if v.get(key,[]).size()>WEAPON_SLOT_LIMIT:errors.append("主武器和副武器各最多 5 个槽位")
   for slot in v.get(key,[]):
    if not (slot is float or slot is int) or int(slot)<0 or int(slot)>=v.weapons.size():errors.append("武器槽索引越界: "+key)
  var kit_cost=v.get("cost",-1)
  if not (kit_cost is int or kit_cost is float) or float(kit_cost)<0 or float(kit_cost)!=floor(float(kit_cost)):errors.append("套件 COST 必须为非负整数")
  if v.has("loadout"):
   var spec=v.loadout
   for equipment in spec.get("library",{}).values():
    if int(equipment.get("index",-1))<0 or int(equipment.get("index",-1))>=v.weapons.size():errors.append("装备库武器索引越界")
  for layer in v.unit.get("layers",[]):
   if not v.unit.get("skeleton",{}).has(layer.get("bone","")):errors.append("贴图层引用不存在的骨架: "+str(layer.get("bone")))
   if not v.unit.get("materials",{}).get("textures",{}).has(layer.get("texture","")):errors.append("贴图层缺少材质映射: "+str(layer.get("texture")))
   var rule:Dictionary=layer.get("weaponVisual",{})
   if not str(rule.get("mode","inherit")) in ["inherit","held","holstered","mount","always","hidden"]:errors.append("未知武器视觉策略")
   for state in ["held","holstered"]:
    var mount:Dictionary=rule.get(state,{})
    if mount.has("bone") and not v.unit.skeleton.has(mount.bone):errors.append("武器挂点不存在: "+str(mount.bone))
    if mount.has("texture") and not v.unit.materials.textures.has(mount.texture):errors.append("武器挂点贴图不存在")
  for weapon in v.weapons:
   if str(weapon.get("id","")).is_empty():errors.append("武器缺少 ID")
   if float(weapon.get("tuning",{}).get("interval",0.1))<=0:errors.append("发射间隔必须大于零")
  if v.has("transformed"):
   var combined=preload("res://scripts/core/loadout_builder.gd").alternate_variant(v)
   errors.append_array(validate({"id":data.id,"variants":[combined]}))
  for ability in v.unit.get("abilities",[]):
   if not ability is Dictionary or not ability.has("id") or not ability.has("type"):errors.append("技能必须有 id 与 type");continue
   var form=ability.get("form",{})
   if form is Dictionary and (form.has("weapons") or form.has("main_slots") or form.has("secondary_slots")):
    var count=form.get("weapons",v.weapons).size()
    for key in ["main_slots","secondary_slots"]:
     if form.get(key,[]).size()>WEAPON_SLOT_LIMIT:errors.append("系统形态主武器和副武器各最多 5 个槽位")
     for index in form.get(key,v.get(key,[])):
      if int(index)<0 or int(index)>=count:errors.append("系统形态武器槽索引越界")
 for name in resolved.get("animations",{}):
  var clip=resolved.animations[name]
  if float(clip.get("duration",0))<0:errors.append("动画时长不能为负数: "+name)
  for tracks in clip.get("curves",{}).values():
   for keys in tracks.values():
    var last:float=-1
    for key in keys:
     if not key is Array or key.size()<2:errors.append("无效关键帧: "+name);continue
     if float(key[0])<last or float(key[0])>float(clip.duration):errors.append("关键帧必须有序且在时长内: "+name)
     last=float(key[0])
 return errors
static func check_refs(value,errors:Array[String],stack:Array)->void:
 if value is Array:
  for item in value:check_refs(item,errors,stack)
 elif value is Dictionary:
  if value.has("$ref"):
   var ref=str(value["$ref"])
   if ref in stack:errors.append("通用资源循环引用: "+ref);return
   var parts=ref.split("/")
   if parts.size()!=2 or not parts[0] in ["weapons","shields","skills"] or not valid_id(parts[1]):errors.append("无效通用资源引用: "+ref);return
   var resource=read(ROOT+"/library/"+ref+".json")
   if resource.is_empty():errors.append("找不到通用资源: "+ref);return
   check_refs(resource,errors,stack+[ref])
  for child in value.values():check_refs(child,errors,stack)
static func save(path:String,data:Dictionary)->Error:
 var resources=preload("res://scripts/core/unit_resources.gd")
 resources.save_error=OK
 data=resources.pack(data)
 if resources.save_error!=OK:return resources.save_error
 var absolute=ProjectSettings.globalize_path(path)
 var error=DirAccess.make_dir_recursive_absolute(absolute.get_base_dir())
 if error!=OK:return error
 var file=FileAccess.open(path+".tmp",FileAccess.WRITE)
 if file==null:return FileAccess.get_open_error()
 file.store_string(resources.format_json(data) + "\n");file.close()
 if FileAccess.file_exists(path):
  error=DirAccess.copy_absolute(absolute,absolute+".bak")
  if error!=OK:return error
 return DirAccess.rename_absolute(absolute+".tmp",absolute)
