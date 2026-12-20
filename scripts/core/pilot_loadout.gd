extends RefCounted
## Combat-only infantry. Deliberately excluded from the hangar and starting roster.
const ID := "Pilot"
const SUIT := "res://assets/pilots/infantry/EFSF_0079_Pilot_Yellow_%d.png"
const RESOURCES = preload("res://scripts/core/unit_resources.gd")

static func weapon(rocket: bool) -> Dictionary:
	var source := "EF_GroundTypeBazooka" if rocket else "EF_90mmMG"
	var w: Dictionary = RESOURCES.resolve({"$resource":"res://data/library/weapons/%s/weapon.json" % source}).duplicate(true)
	w.id = "Pilot_Bazooka" if rocket else "Pilot_MG"
	w.name = "驾驶员火箭筒" if rocket else "驾驶员机枪"
	w.localization = {"zh":{"name":w.name}, "en":{"name":"Pilot Bazooka" if rocket else "Pilot Machine Gun"},
		"ja":{"name":"携帯バズーカ" if rocket else "携帯マシンガン"}}
	w.muzzle = {"layer":w.id, "point":{"x":3.0 if rocket else 3.5, "y":-11.5 if rocket else -12.5}}
	w.requiredParts = []
	w.clip = ""
	w.boostSpeedPenalty = 0
	w.turnSpeedPenalty = 0
	w.tuning.magazine = 3 if rocket else 30
	w.ammoCapacity = w.tuning.magazine
	w.tuning.reload = 1.5
	w.tuning.windup = 0.0
	w.tuning.interval = 0.8 if rocket else 0.1
	w.tuning.switchTime = 0.25
	w.tuning.range = 900 if rocket else 650
	w.tuning.lifetime = w.tuning.range / float(w.tuning.speed)
	w.burst.cooldown = w.tuning.interval
	w.projectile.forwardOffset = 0
	w.projectile.scale = 0.36 if rocket else 0.24
	w.damage = 200 if rocket else 45
	w.damagePerShot = w.damage
	w.damageComponents = {"shell":w.damage}
	w.damageProfile = {"direct":{"components":w.damageComponents, "dp":200 if rocket else 12}}
	if rocket:
		w.explosionDamage = 100
		w.explosionDamageComponents = {"shell":100}
		w.explosionDp = 100
		w.damageProfile.area = {"components":{"shell":100}, "dp":100}
		w.explosionRadius = 60
		w.explosionInnerRadius = 30
	return w

static func build(catalog) -> Dictionary:
	var unit := {"id":ID, "name":"驾驶员", "code":ID, "tags":["Pilot"], "stats":{"hp":300, "cost":25, "adaptability":{"ground":100,"space":100}},
		"mobility":{"moveSpeed":0.4, "moveRotateSpeed":120.0, "boostSpeed":0.4, "boostRotateSpeed":120.0},
		"duel":{"dpMax":1000}, "abilities":[], "defenses":{}, "shield":{}, "boostCapacity":125,
		"skeleton":{"Body":{"x":0.0,"y":0.0}}, "materials":{"textures":{}}, "layers":[]}
	var weapons := [weapon(false), weapon(true)]
	for i in weapons.size():
		var key: String = weapons[i].id
		unit.materials.textures[key] = SUIT % (4 + i)
		unit.layers.append({"name":key,"bone":"Body","texture":key,"order":1,"scale":0.85,"visibleWhen":{"heldWeapon":key}})
	var presentation: Dictionary = catalog.presentation.duplicate(true)
	presentation.deathDelay = 0.0
	return {"unit":unit,"weapons":weapons,"kit":"standard","kit_name":"驾驶员","cost":25,"base_cost":25,"kit_cost":0,
		"main_slots":[0,1],"secondary_slots":[],"skills":[],"animations":{},"audio":catalog.audio,"presentation":presentation}
