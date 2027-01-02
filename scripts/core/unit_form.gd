extends RefCounted
# Same definition is used by the editor preview and live system transformations.
static func apply(base:Dictionary,form:Dictionary)->Dictionary:
 var result=base.duplicate(true)
 if form.get("unit") is Dictionary:result.unit=preload("res://scripts/core/authored_catalog.gd").merge(result.unit,form.unit)
 for key in ["weapons","main_slots","secondary_slots","skills","loadout","animations"]:
  if form.has(key):result[key]=form[key].duplicate(true)
 for key in ["boostSpeedDelta","turnSpeedDelta"]:
  if form.has(key):result[key]=form[key]
 if form.get("abilities") is Array:result.unit.abilities=form.abilities.duplicate(true)
 for key in form.get("textures",{}):result.unit.materials.textures[key]=form.textures[key]
 for override in form.get("layers",[]):
  for layers in [result.unit.layers,result.get("loadout",{}).get("layers",[])]:
   for layer in layers:
    if layer.name==override.name:layer.merge(override,true)
 return result
