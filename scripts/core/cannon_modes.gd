extends RefCounted
## Mode is local to the equipped slot. A shot keeps its original dictionary
## through windup, linked barrels, owner prediction and network replication.
const DIRECT := 0
const ARC := 1

static func supports(w:Dictionary) -> bool:
	return w.get("category")=="cannon" and w.get("type")=="shell" and w.has("projectile") and not w.has("mortar") and not w.has("airBomb")

static func current(w:Dictionary) -> int:
	if not supports(w): return -1
	var p:Dictionary = w.projectile
	return ARC if p.get("groundTarget",false) or p.get("explodeAtTarget",false) else DIRECT

static func switch(w:Dictionary, original:Dictionary) -> Dictionary:
	if not supports(w): return w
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
		if original.has("fullCharge"):
			# The alternate arc must land the charged payload, without adding
			# splash to the shared direct-fire definition.
			var full: Dictionary = original.fullCharge.duplicate()
			if full.has("damageComponents") and not full.has("explosionDamageComponents"):
				full.explosionDamageComponents = full.damageComponents
			if full.has("dpDamage") and not full.has("explosionDp"):
				full.explosionDp = full.dpDamage
			result.fullCharge = full
	return result
