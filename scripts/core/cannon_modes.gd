extends RefCounted
## Mode is local to the equipped slot. A shot keeps its original dictionary
## through windup, linked barrels, owner prediction and network replication.
const DIRECT := 0
const ARC := 1
const SABER := 2
const HIGH_OUTPUT := 3

static func supports(w:Dictionary) -> bool:
	if w.has("meleeCharge"): return true
	return w.get("category")=="cannon" and w.get("type")=="shell" and w.has("projectile") and not w.has("mortar") and not w.has("airBomb")

static func current(w:Dictionary) -> int:
	if not supports(w): return -1
	if w.has("meleeCharge"): return HIGH_OUTPUT if w.get("highOutput",false) else SABER
	var p:Dictionary = w.projectile
	return ARC if p.get("groundTarget",false) or p.get("explodeAtTarget",false) else DIRECT

static func switch(w:Dictionary, original:Dictionary) -> Dictionary:
	if w.has("meleeCharge"):
		# Keep the runtime-retimed combo stages and the slot's cooldown.
		var copy := w.duplicate()
		if w.get("highOutput",false): copy.erase("highOutput")
		else: copy.highOutput = true
		return copy
	var next := DIRECT if current(w)==ARC else ARC
	if current(original)==next: return original
	var result := original.duplicate()
	var p:Dictionary = original.projectile.duplicate()
	result.projectile = p
	p.groundTarget = next==ARC
	p.explodeAtTarget = false
	p.noCollision = next==ARC
	if next==ARC and preload("res://scripts/core/weapon_distances.gd").outer(original)<=0.0:
		# A direct-only cannon needs a landing payload. Keep the same shell
		# damage and give it a small footprint only while firing indirectly.
		result.explosionRadius = 90.0
		result.explosionInnerRadius = 45.0
		result.explosionDamageComponents = original.get("damageComponents",{"shell":original.get("damage",0)})
	return result
