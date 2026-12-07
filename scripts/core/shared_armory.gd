extends RefCounted
const Store=preload("res://scripts/core/authored_catalog.gd")
static var weapons:Dictionary={}
static var projectiles:Dictionary={}
static var loaded:=false
static func reload():
 weapons.clear();projectiles.clear()
 for kind in ["global_weapons","projectiles"]:
  for path in Store.files(Store.ROOT+"/"+kind):
   var data=Store.read(path)
   if not data.is_empty():(weapons if kind=="global_weapons" else projectiles)[path.get_file().get_basename()]=data
 loaded=true
static func weapon(source:Dictionary)->Dictionary:
 if not loaded:reload()
 var patch:Dictionary=weapons.get(str(source.get("id","")),{})
 var result=Store.merge(source,patch) if not patch.is_empty() else source
 var projectile_id=str(result.get("projectile_id",""))
 if projectiles.has(projectile_id):result=Store.merge(result,projectiles[projectile_id])
 return preload("res://scripts/core/launcher_rules.gd").normalize(result)
static func apply(value):
 if not loaded:reload()
 if weapons.is_empty() and projectiles.is_empty():return value
 if value is Array:return value.map(func(v):return apply(v))
 if not value is Dictionary:return value
 var result=value.duplicate()
 for key in ["weapons","variants","transformed","unit","abilities","form"]:
  if not value.has(key):continue
  if key=="weapons" and value[key] is Array:result[key]=value[key].map(func(w):return weapon(w))
  else:result[key]=apply(value[key])
 return result
