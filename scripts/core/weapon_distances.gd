extends RefCounted
# Only old imported configs need sprite-local -> world distance conversion.
const LEGACY_DISTANCE_TO_WORLD := 2.6
static func inner(w: Dictionary) -> float:
 return float(w.get("explosionInnerRadius",float(w.get("nativePayload",{}).get("ProjectileExplosionRange",0))*LEGACY_DISTANCE_TO_WORLD))
static func outer(w: Dictionary) -> float:
 var n: Dictionary = w.get("nativePayload",{})
 return maxf(0,float(w.get("explosionRadius",maxf(float(n.get("ProjectileExplosionRange",0)),float(n.get("ProjectileBlastRange",0)))*LEGACY_DISTANCE_TO_WORLD)))
