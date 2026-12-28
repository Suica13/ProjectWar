extends RefCounted

# A body length is the standard MS collision diameter, independent of zoom.
const BODY := 60.0
const GRENADE_RANGE := 4.0 * BODY
const ITEM_RANGE := 10.0 * BODY
const ITEM_SPEED := 900.0
const ITEM_SCALE := 1.0 / 2.6

static func item(w: Dictionary) -> bool:
	return w.has("delivery") and w.delivery.get("kind","") in ["mine","ammo_pack"]

static func applies(w: Dictionary) -> bool:
	if item(w): return true
	if w.has("mortar") or w.has("airBomb"): return false
	return w.get("parameters",{}).get("kind",w.get("category"))=="grenade" or w.get("projectile",{}).get("throwArc",false)

static func reach(w: Dictionary) -> float:
	if item(w): return ITEM_RANGE
	# Other hand-thrown explosives (e.g. Wappa C4) keep their own range.
	if w.get("projectile",{}).get("throwArc",false):
		return maxf(0.0,float(w.get("tuning",{}).get("range",GRENADE_RANGE)))
	return GRENADE_RANGE

static func configure(w: Dictionary) -> void:
	if not applies(w): return
	var field := item(w)
	var tuning: Dictionary = w.get("tuning",{}).duplicate()
	tuning.range = reach(w)
	w.tuning = tuning
	if not field: return
	tuning.speed = ITEM_SPEED
	tuning.windup = 0.35
	w.secondaryWindup = 0.35
	w.throwRelease = 0.35
	w.clip = "Common_Throw_A"
	w.type = "shell"
	w.sound = {"file":"res://assets/sounds/Throw_1.ogg","volume":0.6}
	w.projectile = {"texture":"res://assets/shared/field/" + ("mine_safe" if w.delivery.kind=="mine" else "ammo_pack_closed") + ".png",
		"scale":ITEM_SCALE,"groundTarget":true,"spinDegreesPerSecond":360.0}
	w.muzzleEffects = []
	for key in ["visualFx","fireEffect","flame","airBomb","mortar","warhead"]:
		w.erase(key)

static func count(w: Dictionary) -> int:
	return clampi(int(w.delivery.get("count",1)),1,16) if item(w) and w.delivery.kind=="mine" else 1

static func destination(actor, w: Dictionary, aim: Vector2, index := 0) -> Vector2:
	var center: Vector2 = w.get("runtime_throw_origin",actor.position)
	var distance := reach(w)
	var offset := (aim-center).limit_length(distance) if aim.is_finite() and aim!=Vector2.ZERO else Vector2.from_angle(actor.facing)*distance
	var end := center+offset
	var city = actor.get_parent().city
	end = end.clamp(Vector2.ZERO,Vector2(city.grid.region.size)*city.CELL-Vector2.ONE)
	offset = end-center
	# Keep a multi-mine dispenser's last mine at the cursor. Compress the
	# spacing for short throws instead of stacking several at the thrower.
	var n := count(w)
	if n>1:
		var spacing := minf(offset.length()/n,maxf(0,float(w.delivery.get("spacing",90))))
		end -= offset.normalized()*spacing*(n-1-index)
	return end

static func height(t: float) -> float:
	return 400.0*t*(1.0-t)
