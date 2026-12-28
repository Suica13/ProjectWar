extends RefCounted
# EXAM/HADES forms are overlays. Preserve inheritance of untouched base
# attributes and never serialize the activating ability inside its own form.
const Forms=preload("res://scripts/core/unit_form.gd")
const Loadouts=preload("res://scripts/core/loadout_builder.gd")
var source:Dictionary
var baseline:Dictionary
var original:Dictionary

func open(base:Dictionary,skill:Dictionary)->Dictionary:
 source=skill.form
 original=source.duplicate(true)
 var draft=Forms.apply(base,source)
 draft.erase("transformed")
 for ability in draft.unit.get("abilities",[]):
  if ability.id==skill.id:ability.erase("form")
 if source.has("loadout"):draft.loadout=source.loadout.duplicate(true)
 for override in source.get("layers",[]):
  for layer in draft.loadout.layers:
   if layer.name==override.name:layer.merge(override,true)
 for key in ["boostSpeedDelta","turnSpeedDelta"]:
  if source.has(key):draft[key]=source[key]
 baseline=draft.duplicate(true)
 return draft

static func _changes(before:Dictionary,after:Dictionary)->Dictionary:
 var patch={}
 for key in after:
  if preload("res://scripts/core/unit_resources.gd").values_equal(before.get(key),after[key]):continue
  patch[key]=_changes(before[key],after[key]) if before.get(key) is Dictionary and after[key] is Dictionary else after[key]
 return patch

func commit(draft:Dictionary):
 var next=original.duplicate(true)
 var unit_patch=_changes(baseline.unit,draft.unit)
 if unit_patch.has("abilities"):
  next.abilities=unit_patch.abilities
  unit_patch.erase("abilities")
 for field in ["weapons","main_slots","secondary_slots","skills","boostSpeedDelta","turnSpeedDelta"]:
  if draft.get(field)!=baseline.get(field):next[field]=draft[field]
 if draft.loadout!=baseline.loadout or draft.weapons!=baseline.weapons or draft.main_slots!=baseline.main_slots or draft.secondary_slots!=baseline.secondary_slots or next.has("loadout") or next.has("boostSpeedDelta") or next.has("turnSpeedDelta"):
  var effective=Loadouts.build(draft,{})
  if draft.loadout!=baseline.loadout:
   next.weapons=draft.weapons
   next.loadout=draft.loadout
  for field in ["layers","shield","equipmentBoostSpeedPenalty","equipmentTurnSpeedPenalty"]:
   unit_patch[field]=effective.unit[field]
  if effective.unit.materials!=baseline.unit.materials:unit_patch.materials=_changes(baseline.unit.materials,effective.unit.materials)
 if not unit_patch.is_empty():next.unit=preload("res://scripts/core/authored_catalog.gd").merge(next.get("unit",{}),unit_patch)
 source.clear()
 source.merge(next,true)
