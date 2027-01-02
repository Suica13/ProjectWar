extends RefCounted
## Combat-only infantry. Deliberately excluded from the hangar and starting roster.
const ID := "Pilot"
const ART := "res://assets/pilots/infantry/"
const RESOURCES = preload("res://scripts/core/unit_resources.gd")

static func weapon(rocket: bool) -> Dictionary:
	var source := "EF_GroundTypeBazooka" if rocket else "EF_90mmMG"
	var w: Dictionary = RESOURCES.resolve({"$resource":"res://data/library/weapons/%s/weapon.json" % source}).duplicate(true)
	w.id = "Pilot_Bazooka" if rocket else "Pilot_MG"
	w.name = "驾驶员火箭筒" if rocket else "驾驶员机枪"
	w.localization = {"zh":{"name":w.name}, "en":{"name":"Pilot Bazooka" if rocket else "Pilot Machine Gun"},
		"ja":{"name":"携帯バズーカ" if rocket else "携帯マシンガン"}}
	w.muzzle = {"layer":w.id, "point":{"x":2.0 if rocket else 1.0, "y":-11.5 if rocket else -12.5}}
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
	else:
		# Keep infantry damage, cadence and ammo independent of the MS salvo.
		var vulcan: Dictionary = RESOURCES.resolve({"$resource":"res://data/library/weapons/Common_DoubleVulcan_MS/weapon.json"})
		w.projectile = vulcan.projectile.duplicate(true)
		w.projectile.forwardOffset = 0
		w.muzzleEffects = vulcan.muzzleEffects.duplicate()
		w.hitEffect = vulcan.hitEffect
		w.visualFx = {"fire":"small"}
		w.flashAdvance = 0.0
	return w

static func welder() -> Dictionary:
	return {"id":"Pilot_Welder", "name":"焊枪", "type":"welder", "category":"repair",
		"localization":{"zh":{"name":"焊枪"},"en":{"name":"Welding torch"},"ja":{"name":"溶接トーチ"}},
		"icon":ART+"Welder_Icon.png", "sound":{"file":ART+"Welder.wav","volume":0.28},
		"muzzle":{"layer":"Pilot_Welder","point":{"x":3.5,"y":-12.5}},
		"tuning":{"magazine":0,"reload":0,"switchTime":0.25,"windup":0,"range":24,"interval":0.1},
		"fireMode":"auto","parameters":{"kind":"welder"},"requiredParts":[],
		"damage":10, "damageComponents":{}, "clip":""}

static func build(catalog) -> Dictionary:
	var unit := {"id":ID, "name":"驾驶员", "code":ID, "tags":["Pilot"], "stats":{"hp":300, "cost":25, "adaptability":{"ground":100,"space":100}},
		"mobility":{"moveSpeed":0.4, "moveRotateSpeed":120.0, "boostSpeed":0.95, "boostRotateSpeed":150.0},
		"duel":{"dpMax":1000}, "abilities":[], "attackBonuses":{"shell":10,"beam":10},
		"defenses":{"shell":{"percent":10,"flat":0},"beam":{"percent":10,"flat":0},
			"melee":{"percent":10,"flat":0},"dp":{"percent":10,"flat":0},"sp":{"percent":10,"flat":0}},
		"shield":{}, "boostCapacity":125,
		"skeleton":{"Body":{"x":0.0,"y":0.0}}, "materials":{"textures":{}}, "layers":[]}
	preload("res://scripts/core/unit_balance.gd").reset_boost_recovery(unit)
	unit.materials.textures.Body = ART + "Pilot_Grip.png"
	unit.layers.append({"name":"Body","bone":"Body","texture":"Body","order":0,"scale":0.85})
	var weapons := [weapon(false), weapon(true), welder()]
	for i in weapons.size():
		var key: String = weapons[i].id
		unit.materials.textures[key] = ART + key + ".png"
		unit.layers.append({"name":key,"bone":"Body","texture":key,"order":1,"scale":0.85,"visibleWhen":{"heldWeapon":key}})
	var presentation: Dictionary = catalog.presentation.duplicate(true)
	presentation.deathDelay = 0.0
	return {"unit":unit,"weapons":weapons,"kit":"standard","kit_name":"驾驶员","cost":25,"base_cost":25,"kit_cost":0,
		"main_slots":[0,1,2],"secondary_slots":[],"skills":[],"animations":{},"audio":catalog.audio,"presentation":presentation}
