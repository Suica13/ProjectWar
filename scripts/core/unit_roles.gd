extends RefCounted
const IDS=["raid","general","support","normal"]
const LABELS=["突击","泛用","支援","一般"]
static func value(unit:Dictionary)->String:
 var role=str(unit.get("combatRole",""))
 if role in IDS:return role
 var reference=preload("res://scripts/ui/unit_statistics.gd").menu_data()
 role=str(reference.units.get(str(unit.get("id","")),{}).get("role","normal"))
 return role if role in IDS else "normal"
static func label(unit:Dictionary)->String:return LABELS[IDS.find(value(unit))]
