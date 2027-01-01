extends RefCounted
## Mode is local to the equipped slot. A shot keeps its original dictionary
## through windup, linked barrels, owner prediction and network replication.
const DIRECT := 0
const ARC := 1

static var _rules
static func _catalog():
	if _rules == null:
		_rules = preload("res://scripts/core/battle_backend.gd").required("WarWeaponController")
	return _rules

static func supports(w: Dictionary) -> bool:
	return current(w) >= 0

static func current(w: Dictionary) -> int:
	return _catalog().cannon_mode(w)

static func switch(w: Dictionary, original: Dictionary) -> Dictionary:
	return _catalog().cannon_variant(w, original, preload("res://scripts/core/weapon_distances.gd").outer(original))
